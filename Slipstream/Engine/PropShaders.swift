/// The prop renderer's shaders (`PropField`): `Shaders/Gfx/Props.msl`. They are compiled with `Shaders.msl`, appended to
/// it at launch, so they light props with the same `shadeWorld` as the city's boxes and use its normal mapping.
enum PropShaders {
    static let source = "\n#include \"Gfx/Props.msl\"\n"
}
