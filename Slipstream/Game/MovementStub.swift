// TEMPORARY until the movement branch merges (it provides the real skydive in Movement.swift).
extension Game {
    func beginSkydive(_ s: Soldier, velocity: float3) {
        s.vel = velocity
        s.onGround = false
    }
}
