/// The flight video's Metal shaders, compiled when the first video screen opens.
///
/// They are text on purpose: a `.metal` file needs Xcode's separately downloaded Metal
/// toolchain on every machine that builds Moves, and compiling these takes a moment once.
///
/// The globe is not a mesh. Each pixel follows its ray to a sphere of radius 1 and reads
/// the Earth picture there, so the edge is smooth at any size and there is nothing to load
/// but the picture.
enum FlightFilmShaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct GlobeVertex { float4 position [[position]]; float2 view; };

    vertex GlobeVertex globeVertex(uint id [[vertex_id]]) {
        float2 corner = float2(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0);
        GlobeVertex out;
        out.position = float4(corner, 0, 1);
        out.view = corner;
        return out;
    }

    static float noise(float3 a) {
        return fract(sin(dot(a, float3(12.9898, 78.233, 37.719))) * 43758.5453);
    }

    static float3 earth(texture2d<float> picture, sampler reader, float2 place, float2 dx, float2 dy, float level) {
        float scale = exp2(level);
        return picture.sample(reader, place, gradient2d(dx * scale, dy * scale)).rgb;
    }

    // The order of these is written out in FlightFilmRenderer.globeValues.
    fragment float4 globeFragment(GlobeVertex in [[stage_in]],
                                  constant float4 *value [[buffer(0)]],
                                  texture2d<float> picture [[texture(0)]]) {
        constexpr sampler reader(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge, max_anisotropy(8));
        const float pi = 3.14159265;
        float3 eye = value[0].xyz, ahead = value[1].xyz, right = value[2].xyz, up = value[3].xyz;
        float lift = value[0].w, focal = value[1].w, aspect = value[2].w, shift = value[3].w;
        float3 ocean = value[4].rgb, land = value[5].rgb, relief = value[6].rgb, city = value[7].rgb;
        float cityStrength = value[4].w, cityGlow = value[5].w, inside = value[6].w, outside = value[7].w;
        float3 air = value[8].rgb, halo = value[9].rgb, space = value[10].rgb, coast = value[11].rgb;
        float stars = value[8].w, edgeShade = value[9].w, coastStrength = value[10].w, time = value[11].w;
        // 0 night, 1 day, 2 paper; and the size of a grain in pixels.
        int ground = int(value[12].x);
        float grainSize = value[12].y;

        float2 v = in.view;
        float3 ray = normalize(ahead + right * ((v.x - shift) * aspect / focal) + up * ((v.y - lift) / focal));
        float along = dot(eye, ray);
        float reach = dot(eye, eye);
        float hit = along * along - reach + 1.0;
        float nearest = sqrt(max(reach - along * along, 0.0));

        float3 color = space;
        if (stars > 0.0) {
            float3 cell = floor(ray * 260.0);
            float3 part = fract(ray * 260.0) - 0.5;
            if (noise(cell) > 0.9965) {
                color += stars * float3(0.75, 0.8, 1.0) * smoothstep(0.32, 0.0, length(part)) * (0.25 + 0.75 * noise(cell + 3.0));
            }
        }
        float above = max(nearest - 1.0, 0.0);
        color += air * outside * exp(-above * 17.0) + halo * 0.16 * exp(-above * 4.5);
        if (ground == 2) {
            color *= 0.985 + 0.03 * noise(float3(floor(in.position.xy / grainSize), 1.0));
            color *= 1.0 - 0.16 * exp(-above * 26.0);
        }

        // Worked out off the globe too, so the sampling rate is right at its edge.
        float3 normal = normalize(eye + ray * (-along - sqrt(max(hit, 0.0))));
        float2 place = float2(atan2(normal.y, normal.x) / (2.0 * pi) + 0.5, 0.5 - asin(clamp(normal.z, -1.0, 1.0)) / pi);
        // Longitude jumps from 180 to -180 in the Pacific: take the rate of whichever copy does not.
        float2 other = float2(fract(place.x + 0.5), place.y);
        float2 ax = dfdx(place), ay = dfdy(place), bx = dfdx(other), by = dfdy(other);
        float2 dx = abs(ax.x) < abs(bx.x) ? ax : bx;
        float2 dy = abs(ay.x) < abs(by.x) ? ay : by;

        if (hit > 0.0) {
            float3 sample = earth(picture, reader, place, dx, dy, -0.35);
            float facing = max(dot(normal, -ray), 0.0);
            float3 surface;
            if (ground == 1) {
                float gray = dot(sample, float3(0.3, 0.59, 0.11));
                surface = max(mix(float3(gray), sample, 1.12), 0.0);
                surface = pow(surface, float3(0.88)) * 1.12 + float3(0.0, 0.012, 0.03);
                float3 sun = normalize(normalize(eye) + 0.55 * up - 0.45 * right);
                surface *= 0.62 + 0.5 * max(dot(normal, sun), 0.0);
            } else if (ground == 2) {
                float3 soft = earth(picture, reader, place, dx, dy, 1.2);
                // Water is bluer than it is red, however deep or shallow.
                float2 blue = float2((sample.b - sample.r) / (sample.b + sample.r + 0.03),
                                     (soft.b - soft.r) / (soft.b + soft.r + 0.03));
                float2 dry = 1.0 - smoothstep(float2(0.16), float2(0.32), blue);
                float bright = dot(sample, float3(0.3, 0.59, 0.11));
                float grain = noise(float3(floor(place * float2(5200.0, 2600.0)), 2.0));
                float3 earthTone = mix(land, float3(0.86, 0.79, 0.60), smoothstep(-0.02, 0.13, sample.r - sample.g));
                earthTone = mix(earthTone, float3(0.97, 0.95, 0.90), smoothstep(0.5, 0.8, bright));
                earthTone *= 0.90 + 0.34 * clamp(bright, 0.0, 0.5) + 0.05 * grain;
                float3 sea = ocean * (0.95 + 0.16 * clamp(sample.b - 0.1, 0.0, 0.4)) + 0.012 * grain;
                surface = mix(sea, earthTone, dry.x);
                surface = mix(surface, coast, coastStrength * clamp(dry.y * (1.0 - dry.y) * 4.0, 0.0, 1.0) * (1.0 - 0.55 * dry.x));
            } else {
                // The night picture is stored as red and blue only; blue shows the land, and
                // red above it is lamplight.
                float2 night = sample.rg;
                float2 near = earth(picture, reader, place, dx, dy, 2.6).rg;
                float2 far = earth(picture, reader, place, dx, dy, 4.6).rg;
                float ashore = smoothstep(0.07, 0.17, night.y);
                float bright = 0.4 * night.x + 0.6 * night.y;
                surface = mix(ocean, land + relief * max(bright - 0.09, 0.0) * 0.9, ashore);
                float lit = smoothstep(0.02, 0.42, night.x - night.y * 0.78);
                float glow = max(near.x - near.y * 0.8, 0.0) * 0.75 + max(far.x - far.y * 0.8, 0.0) * 0.55;
                surface += cityStrength * city * lit * (0.55 + 0.9 * night.x) + cityGlow * city * float3(1.0, 0.76, 0.6) * glow;
            }
            surface *= (1.0 - edgeShade) + edgeShade * pow(facing, 0.45);
            if (ground == 2) {
                surface = mix(surface, air, inside * pow(1.0 - facing, 2.4));
            } else {
                surface += air * (inside * pow(1.0 - facing, 3.2) + 0.03);
            }
            color = mix(color, surface, smoothstep(0.0, 0.0015 * sqrt(reach), 1.0 - nearest));
        }
        if (ground == 0) {
            color = 1.0 - exp(-color * 1.35);
            color = pow(color, float3(0.96));
        }
        // A trace of grain hides the bands a dark gradient leaves in the video.
        color += (noise(float3(v, time)) - 0.5) / 255.0;
        return float4(color, 1.0);
    }

    struct Segment { float4 ends; float4 color; float4 glow; float4 shape; };

    struct LineVertex {
        float4 position [[position]];
        float2 place;
        float2 a [[flat]];
        float2 b [[flat]];
        float4 color [[flat]];
        float4 glow [[flat]];
        float4 shape [[flat]];
    };

    // canvas: width, height, pixels per design point, 1 when the glow is light.
    vertex LineVertex lineVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                                 const device Segment *segments [[buffer(0)]],
                                 constant float4 &canvas [[buffer(1)]]) {
        Segment segment = segments[instance];
        float2 a = segment.ends.xy, b = segment.ends.zw;
        float2 along = b - a;
        float size = length(along);
        along = size > 0.0001 ? along / size : float2(1, 0);
        float2 across = float2(-along.y, along.x);
        float reach = segment.shape.x + 1.5 + segment.shape.y * 2.8;
        float2 corner = float2((id & 1) ? 1.0 : -1.0, (id & 2) ? 1.0 : -1.0);
        float2 place = (corner.x < 0 ? a : b) + along * corner.x * reach + across * corner.y * reach;
        LineVertex out;
        out.position = float4(place.x / canvas.x * 2.0 - 1.0, 1.0 - place.y / canvas.y * 2.0, 0, 1);
        out.place = place;
        out.a = a;
        out.b = b;
        out.color = segment.color;
        out.glow = segment.glow;
        out.shape = segment.shape;
        return out;
    }

    fragment float4 lineFragment(LineVertex in [[stage_in]], constant float4 &canvas [[buffer(1)]]) {
        float2 along = in.b - in.a;
        float part = clamp(dot(in.place - in.a, along) / max(dot(along, along), 0.0001), 0.0, 1.0);
        float away = length(in.place - in.a - along * part);
        float soft = 0.7 / canvas.z;
        float line = in.color.a * (1.0 - smoothstep(in.shape.x - soft, in.shape.x + soft, away));
        float glow = in.shape.y > 0.0 ? in.glow.a * exp(-0.5 * (away * away) / (in.shape.y * in.shape.y)) : 0.0;
        float core = in.shape.w * (1.0 - smoothstep(in.shape.z - soft, in.shape.z + soft, away));
        float3 color = mix(in.color.rgb, float3(1.0), core);
        // Light adds to the globe behind it; a shade covers it.
        float cover = canvas.w > 0.5 ? 0.0 : glow;
        return float4(in.glow.rgb * glow * (1.0 - line) + color * line, cover * (1.0 - line) + line);
    }

    fragment float4 overlayFragment(GlobeVertex in [[stage_in]], texture2d<float> lines [[texture(0)]]) {
        return lines.read(uint2(in.position.xy));
    }
    """
}
