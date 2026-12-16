"""
Fills in the paper's missing security experiment (Section V-E, Table IV,
Fig. 1): trains a lightweight classifier on OBSERVABLE error-related
signals only (not internal weights/history) to test whether input-class
information leaks through the corrector's error-related outputs.

Two input classes with MATCHED first-order statistics (mean, variance) so
the classifier can't just cheat on amplitude differences - matching the
paper's stated methodology (Section V-C). Example: class A = FIR-style
correlated signal, class B = uniform-random - both quantized to the same
range, but differing in TEMPORAL/STRUCTURAL correlation, not magnitude.

Uses your already-validated ErrorRecoveryModel as the RTL-equivalent
trace generator.
"""
import numpy as np
from sklearn.linear_model import LogisticRegression
from sklearn.model_selection import train_test_split
from sklearn.metrics import accuracy_score, mutual_info_score
from error_recovery_model import ErrorRecoveryModel

APPROX_BITS_SWEEP = [1, 2, 3, 4, 5]
N_TRACES_PER_CLASS = 1000      # independent traces per class (avoids the
                             # classifier memorizing one specific sequence)
SAMPLES_PER_TRACE = 2000
WINDOW_SIZE = 100            # feature-extraction window length


def standardize_and_quantize(signal, target_std=40.0):
    """Forces the signal to have mean=0 and exactly target_std, then clips."""
    # Standardize to mean 0, std 1
    signal_norm = (signal - np.mean(signal)) / (np.std(signal) + 1e-9)
    # Scale to target std dev
    signal_scaled = signal_norm * target_std
    # Clip to 8-bit signed integer range
    return np.clip(signal_scaled, -128, 127).astype(np.int32)


def generate_class_A_trace(n_samples, seed):
    """FIR-like: correlated signal."""
    rng = np.random.default_rng(seed)
    taps = np.array([1, -3, 0, 9, 16, 9, 0, -3, 1]) / 32.0
    t = np.arange(n_samples + len(taps))
    
    # Generate the base correlated signal
    signal = (0.5 * np.sin(2 * np.pi * 0.01 * t) +
              0.3 * np.sin(2 * np.pi * 0.05 * t) +
              0.1 * rng.standard_normal(len(t)))
    
    a = standardize_and_quantize(signal[:n_samples])
    
    # Static weights for FIR
    w = np.array([int(round(taps[i % len(taps)] * 127)) for i in range(n_samples)])
    return a, w


def generate_class_B_trace(n_samples, seed):
    """Gaussian random: uncorrelated, but strictly matched variance to Class A."""
    rng = np.random.default_rng(seed)
    
    # Use standard normal instead of uniform to avoid bounding artifacts during standardization
    signal = rng.standard_normal(n_samples)
    
    a = standardize_and_quantize(signal)
    
    # Match the W logic used for Class A to ensure the ONLY difference is 'a's temporal structure
    taps = np.array([1, -3, 0, 9, 16, 9, 0, -3, 1]) / 32.0
    w = np.array([int(round(taps[i % len(taps)] * 127)) for i in range(n_samples)])
    
    return a, w


def get_raw(raw_lut, a8, w8):
    return int(raw_lut[int(a8) & 0xFF, int(w8) & 0xFF])


def run_trace(a_seq, w_seq, raw_lut):
    """Runs one sequence through the (validated) corrector, returning the
    OBSERVABLE error-related signal only: predicted-error magnitude per
    cycle (this matches the paper's 'error-related output' observable,
    Section IV-B / Table trace columns - NOT internal weights/history,
    which the attacker is assumed not to have)."""
    corrector = ErrorRecoveryModel()
    observable = []
    for a, w in zip(a_seq, w_seq):
        a8, w8 = int(a) & 0xFF, int(w) & 0xFF
        raw = get_raw(raw_lut, a8, w8)
        # step() also updates internal state; we only KEEP the predicted
        # error magnitude as the externally observable signal
        corrected = corrector.step(a8, w8, raw, hist_update_en=True)
        pred_error = corrected - raw  # proxy for e_hat[n] (observable delta)
        observable.append(abs(pred_error))
    return np.array(observable)


def extract_features(observable_window):
    """Eq. (9)-(11) in the paper: mean, std, min, max, transition count,
    mean abs sample-to-sample change."""
    mu = observable_window.mean()
    sigma = observable_window.std()
    mn = observable_window.min()
    mx = observable_window.max()
    diffs = np.diff(observable_window)
    n_trans = np.sum(diffs != 0)
    mean_abs_change = np.mean(np.abs(diffs)) if len(diffs) > 0 else 0.0
    return [mu, sigma, mn, mx, n_trans, mean_abs_change]


def build_dataset(approx_bits, raw_lut):
    """Builds (features, labels) with TRACE-LEVEL train/test separation,
    per paper Section V-E ('trace-level rather than sample-level
    separation... to avoid artificially high accuracy')."""
    X, y, trace_id = [], [], []
    tid = 0
    for cls, gen_fn in [(0, generate_class_A_trace), (1, generate_class_B_trace)]:
        for i in range(N_TRACES_PER_CLASS):
            a_seq, w_seq = gen_fn(SAMPLES_PER_TRACE, seed=1000 * approx_bits + i)
            observable = run_trace(a_seq, w_seq, raw_lut)
            # split each trace into non-overlapping windows -> multiple
            # feature vectors per trace, all sharing the same trace_id
            for start in range(0, len(observable) - WINDOW_SIZE, WINDOW_SIZE):
                window = observable[start:start + WINDOW_SIZE]
                X.append(extract_features(window))
                y.append(cls)
                trace_id.append(tid)
            tid += 1
    return np.array(X), np.array(y), np.array(trace_id)


def trace_level_split(X, y, trace_id, test_frac=0.3, seed=42):
    """Splits by TRACE while enforcing strict class stratification."""
    from sklearn.model_selection import train_test_split
    
    unique_traces = np.unique(trace_id)
    # Extract the single true label for each unique trace
    trace_labels = [y[np.where(trace_id == t)[0][0]] for t in unique_traces]
    
    # Stratified split at the trace ID level
    train_traces, test_traces = train_test_split(
        unique_traces, test_size=test_frac, stratify=trace_labels, random_state=seed
    )
    
    test_traces = set(test_traces)
    test_mask = np.array([t in test_traces for t in trace_id])
    
    return X[~test_mask], X[test_mask], y[~test_mask], y[test_mask]


def compute_classifier_mi(clf, X, y, n_bins=10):
    """
    Estimates a lower bound of joint Mutual Information by measuring the MI 
    between the classifier's predicted probabilities and the true labels.
    This captures the multivariate interactions the classifier exploits.
    """
    # Extract the continuous probability of belonging to Class 1
    y_proba = clf.predict_proba(X)[:, 1]
    
    # Bin the probabilities (0.0 to 1.0)
    bins = np.linspace(0, 1.0 + 1e-9, n_bins)
    digitized_proba = np.digitize(y_proba, bins)
    
    return mutual_info_score(y, digitized_proba)


if __name__ == "__main__":
    # Updated headers to show all three accuracy checks
    print(f"{'Bits':<6}{'Normal(%)':<12}{'Shuffled(%)':<14}{'Amp-Only(%)':<14}{'MI':<10}")
    
    for approx_bits in APPROX_BITS_SWEEP:
        # NOTE: Make sure the file path matches where your .npy files are stored
        raw_lut = np.load(f'lut_raw_bits{approx_bits}.npy')
        X, y, trace_id = build_dataset(approx_bits, raw_lut)
        X_train, X_test, y_train, y_test = trace_level_split(X, y, trace_id)

        # 1. BASELINE (All features, real labels)
        clf = LogisticRegression(max_iter=1000)
        clf.fit(X_train, y_train)
        acc_normal = accuracy_score(y_test, clf.predict(X_test)) * 100.0

        # 2. ZERO-KNOWLEDGE BASELINE (Proves random guessing is 50%)
        from sklearn.dummy import DummyClassifier
        clf_dummy = DummyClassifier(strategy='uniform', random_state=42)
        clf_dummy.fit(X_train, y_train)
        acc_shuffled = accuracy_score(y_test, clf_dummy.predict(X_test)) * 100.0

        # 3. FEATURE ABLATION (Amplitude only)
        # Slicing [:, :2] isolates just mu and sigma
        X_train_amp = X_train[:, :2]
        X_test_amp = X_test[:, :2]
        clf_amp = LogisticRegression(max_iter=1000)
        clf_amp.fit(X_train_amp, y_train)
        acc_amp = accuracy_score(y_test, clf_amp.predict(X_test_amp)) * 100.0

        # 4. CLASSIFIER-BASED MUTUAL INFORMATION
        mi = compute_classifier_mi(clf, X_test, y_test)

        # Print the side-by-side results
        print(f"{approx_bits:<6}{acc_normal:<12.2f}{acc_shuffled:<14.2f}{acc_amp:<14.2f}{mi:<10.4f}")