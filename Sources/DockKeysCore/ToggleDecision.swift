public enum ToggleDecision {
    /// Active does not imply visible: minimized and no-window apps remain active.
    /// If visibility cannot be established, prefer reopening over hiding.
    public static func shouldHide(isActive: Bool, hasVisibleWindow: Bool?) -> Bool {
        isActive && hasVisibleWindow == true
    }
}
