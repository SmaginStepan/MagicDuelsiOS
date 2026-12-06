/// MetalCanvas's shaders, compiled when the app starts: building a .metal file needs Xcode's separate
/// Metal Toolchain component, compiling from source needs nothing extra.
enum Shaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    // Matches MetalCanvas.Vertex.
    struct Vertex {
        float2 position;
        float2 uv;
        float4 color;
        float4 extra;
        uint mode;
        uint pad;
    };

    struct Varyings {
        float4 position [[position]];
        float2 uv;
        float4 color;
        float4 extra;
        uint mode [[flat]];
    };

    vertex Varyings canvasVertex(uint id [[vertex_id]],
                                 const device Vertex *vertices [[buffer(0)]],
                                 constant float2 &viewport [[buffer(1)]]) {
        Vertex v = vertices[id];
        Varyings out;
        out.position = float4(v.position.x / viewport.x * 2 - 1, 1 - v.position.y / viewport.y * 2, 0, 1);
        out.uv = v.uv;
        out.color = v.color;
        out.extra = v.extra;
        out.mode = v.mode;
        return out;
    }

    // Everything is premultiplied and blended in sRGB space, as on Android.
    fragment float4 canvasFragment(Varyings in [[stage_in]], texture2d<float> image [[texture(0)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_zero);
        if (in.mode == 0) {
            return in.color;
        }
        if (in.mode == 5) { // radial gradient: uv is the offset from the centre in radii
            return mix(in.color, in.extra, saturate(length(in.uv)));
        }
        float4 t = image.sample(s, in.uv);
        if (in.mode == 2) {        // SRC_ATOP
            t.rgb = mix(t.rgb, in.extra.rgb * t.a, in.extra.a);
        } else if (in.mode == 3) { // MULTIPLY
            t.rgb *= in.extra.rgb;
        } else if (in.mode == 4) { // grey
            t.rgb = float3(dot(t.rgb, float3(0.213, 0.715, 0.072)));
        } else if (in.mode == 6) { // saturation
            float grey = dot(t.rgb, float3(0.213, 0.715, 0.072));
            t.rgb = mix(float3(grey), t.rgb, in.extra.x);
        } else if (in.mode == 7) { // lighting: times the colour, plus extra
            t.rgb = min(t.rgb * in.color.rgb + in.extra.rgb * t.a, float3(t.a));
        }
        return t * in.color.a;
    }
    """
}
