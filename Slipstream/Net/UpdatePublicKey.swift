/// Slipstream has no update key of its own yet: in-game updating is left out, so no update is ever trusted.
/// (Strike's key is deliberately not reused.)
enum UpdateKey {
    static let publicKey = ""
}
