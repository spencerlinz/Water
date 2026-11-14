/// Written by Tools/update_key.swift: the public half of the key this project's builds are signed with. A game
/// takes an update only if it adds up to a listing signed by the private half, which stays on the Mac that makes
/// the builds. This half is no secret.
enum UpdateKey {
    static let publicKey = "FX5CtUPAK0mkxfvBjMFvAd3IQPUucAmCgV7Tk4Ztk30="
}
