/// Programmes de la carte graphique, compilés au premier export. Les noms suivent ceux de `ReplayRenderer`.
enum ReplayShaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float4x4 view;        // monde -> écran
        float4x4 shadow;      // monde -> carte d'ombre
        float4 eye;           // position, planète (0 ou 1)
        float4 sun;           // direction, échelle des hauteurs
        float4 field;         // origine x et y, 1 / côté, éclat des fenêtres
        float4 clock;         // avancement, durée d'apparition, rayon de la planète, demi-largeur du tracé
        float4 fade;          // début et fin du fondu, échelle des arbres, nuit (0 ou 1)
        float4 ambient;
        float4 light;
        float4 paper;         // couleur du lointain
        float4 routeColor;    // couleur, intensité
        float4 ground[9];
        float4 walls[5];
        float4 leaves[2];
    };

    constexpr sampler smooth(coord::normalized, address::clamp_to_edge, filter::linear);
    constexpr sampler shade(coord::normalized, address::clamp_to_edge, filter::linear, compare_func::less_equal);

    static float4 about(float2 place, constant Uniforms &u, texture2d<float> field) {
        return field.sample(smooth, (place - u.field.xy) * u.field.z, level(0));
    }

    // Plan, ou planète : la distance au centre devient un angle.
    static float3 put(float2 place, float height, constant Uniforms &u) {
        if (u.eye.w < 0.5) return float3(place.x, height, place.y);
        float distance = length(place), angle = distance / u.clock.z;
        float2 way = distance > 0.01 ? place / distance : float2(0);
        return float3(way.x * sin(angle), cos(angle), way.y * sin(angle)) * (u.clock.z + height);
    }

    static float3 turn(float2 place, float3 normal, constant Uniforms &u) {
        if (u.eye.w < 0.5) return normal;
        float distance = length(place), angle = distance / u.clock.z;
        float2 way = distance > 0.01 ? place / distance : float2(1, 0);
        float out = dot(normal.xz, way), around = dot(normal.xz, float2(-way.y, way.x));
        float3 up = float3(way.x * sin(angle), cos(angle), way.y * sin(angle));
        return up * normal.y + float3(way.x * cos(angle), -sin(angle), way.y * cos(angle)) * out + float3(-way.y, 0, way.x) * around;
    }

    // Apparition avec un léger dépassement, comme un livre animé.
    static float grown(float birth, constant Uniforms &u) {
        float x = saturate((u.clock.x - birth) / u.clock.y) - 1;
        return max(0.0, 1 + 2.4 * x * x * x + 1.4 * x * x);
    }

    static float sunlit(float4 place, float slope, depth2d<float> map) {
        float3 p = place.xyz / place.w;
        float2 uv = float2(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5);
        if (any(uv < 0) || any(uv > 1) || p.z > 1) return 1;
        float texel = 1.0 / map.get_width(), sum = 0;
        for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++)
            sum += map.sample_compare(shade, uv + float2(x, y) * texel * 1.3, p.z - 0.0012 - 0.002 * slope);
        return sum / 9;
    }

    static float3 lamps(float4 around, constant Uniforms &u) {
        // Lueur du tracé déjà parcouru, posée sur ce qui l'entoure.
        float passed = smoothstep(-0.004, 0.012, u.clock.x - around.z);
        return u.routeColor.rgb * passed * (0.30 * exp(-around.x * around.x / 700) + 0.10 * exp(-around.x / 90)) * u.fade.w;
    }

    // MARK: Sols

    struct FlatIn { float2 place [[attribute(0)]]; float kind [[attribute(1)]]; };
    struct FlatOut { float4 position [[position]]; float3 world; float3 normal; float2 place; float kind [[flat]]; };

    vertex FlatOut flat_vertex(FlatIn in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
        FlatOut out;
        out.world = put(in.place, 0, u);
        out.position = u.view * float4(out.world, 1);
        out.normal = turn(in.place, float3(0, 1, 0), u);
        out.place = in.place;
        out.kind = in.kind;
        return out;
    }

    fragment float4 flat_fragment(FlatOut in [[stage_in]], constant Uniforms &u [[buffer(1)]], texture2d<float> field [[texture(0)]], depth2d<float> map [[texture(1)]]) {
        // La face cachée se juge sur la sphère, pas sur le triangle : un triangle très fin peut pencher.
        if (u.eye.w > 0.5 && dot(in.normal, u.eye.xyz - in.world) < 0) discard_fragment();
        float4 around = about(in.place, u, field);
        int kind = int(in.kind + 0.5);
        float far = smoothstep(u.fade.x, u.fade.y, around.x);
        float3 color = mix(u.ground[kind].rgb, u.paper.rgb, u.eye.w * far), normal = normalize(in.normal);
        float sun = saturate(dot(normal, u.sun.xyz)), shadow = u.fade.w > 0.5 ? 1 : sunlit(u.shadow * float4(in.world, 1), 0.2, map);
        float3 lit = color * (u.ambient.rgb + u.light.rgb * sun * shadow);
        if (u.fade.w > 0.5) {
            float on = smoothstep(0.0, 0.05, u.clock.x - around.y);
            if (kind >= 5) lit += u.ground[kind].rgb * u.ground[kind].w * mix(0.10, 1.0, on);
            else lit += lamps(around, u) * (kind == 4 ? 0.7 : 1.0);
        }
        float known = smoothstep(0.66, 1.0, around.w);
        return float4(mix(lit, u.paper.rgb, max(far * 0.88, 1 - known) * (1 - u.eye.w)), 1);
    }

    // Feuille sans fin sous le décor, ou planète entière.
    struct BaseOut { float4 position [[position]]; float3 world; float3 normal; };

    vertex BaseOut base_vertex(uint id [[vertex_id]], constant Uniforms &u [[buffer(1)]]) {
        BaseOut out;
        if (u.eye.w < 0.5) {
            const float2 corners[6] = { {-1, -1}, {1, -1}, {1, 1}, {-1, -1}, {1, 1}, {-1, 1} };
            float2 place = corners[id % 6] * 60 / u.field.z;
            out.world = float3(place.x, 0, place.y);
            out.normal = float3(0, 1, 0);
        } else {
            const uint2 corners[6] = { {0, 0}, {1, 1}, {1, 0}, {0, 0}, {0, 1}, {1, 1} };
            uint2 cell = uint2((id / 6) % 128, id / 768) + corners[id % 6];
            float a = float(cell.x) / 128 * 2 * M_PI_F, b = float(cell.y) / 64 * M_PI_F;
            out.normal = float3(cos(a) * sin(b), cos(b), sin(a) * sin(b));
            out.world = out.normal * u.clock.z;
        }
        out.position = u.view * float4(out.world, 1);
        return out;
    }

    fragment float4 base_fragment(BaseOut in [[stage_in]], constant Uniforms &u [[buffer(1)]], depth2d<float> map [[texture(1)]]) {
        float3 normal = normalize(in.normal);
        if (u.eye.w < 0.5) return float4(u.paper.rgb * (u.fade.w > 0.5 ? 1 : mix(0.86, 1.0, sunlit(u.shadow * float4(in.world, 1), 0.2, map))), 1);
        float shadow = sunlit(u.shadow * float4(in.world, 1), 0.2, map);
        return float4(u.paper.rgb * (u.ambient.rgb + u.light.rgb * saturate(dot(normal, u.sun.xyz)) * shadow), 1);
    }

    // MARK: Bâtiments

    struct BuildingIn {
        float2 place [[attribute(0)]]; float2 anchor [[attribute(1)]]; float2 facing [[attribute(2)]];
        float2 wall [[attribute(3)]]; float seed [[attribute(4)]]; float height [[attribute(5)]];
    };
    struct BuildingOut {
        float4 position [[position]]; float3 world; float3 normal; float2 wall;
        float roof [[flat]]; float seed [[flat]]; float height [[flat]]; float far [[flat]]; float4 around [[flat]];
    };

    static float3 building_place(BuildingIn in, float4 around, constant Uniforms &u) {
        float far = smoothstep(u.fade.x, u.fade.y, around.x), size = grown(around.y + in.seed * 0.03, u) * (1 - far);
        return put(in.place, in.wall.y * u.sun.w * size - (size < 0.01 ? 2 : 0), u);
    }

    vertex BuildingOut building_vertex(BuildingIn in [[stage_in]], constant Uniforms &u [[buffer(1)]], texture2d<float> field [[texture(0)]]) {
        BuildingOut out;
        out.around = about(in.anchor, u, field);
        out.world = building_place(in, out.around, u);
        out.position = u.view * float4(out.world, 1);
        out.roof = dot(in.facing, in.facing) < 0.5 ? 1 : 0;
        out.normal = turn(in.anchor, out.roof > 0.5 ? float3(0, 1, 0) : float3(in.facing.x, 0, in.facing.y), u);
        out.wall = in.wall;
        out.seed = in.seed;
        out.height = in.height;
        out.far = smoothstep(u.fade.x, u.fade.y, out.around.x);
        return out;
    }

    vertex float4 building_shadow(BuildingIn in [[stage_in]], constant Uniforms &u [[buffer(1)]], texture2d<float> field [[texture(0)]]) {
        return u.shadow * float4(building_place(in, about(in.anchor, u, field), u), 1);
    }

    static float hash(float3 p) { p = fract(p * float3(0.1031, 0.1030, 0.0973)); p += dot(p, p.yxz + 33.33); return fract((p.x + p.y) * p.z); }

    fragment float4 building_fragment(BuildingOut in [[stage_in]], constant Uniforms &u [[buffer(1)]], depth2d<float> map [[texture(1)]]) {
        float3 normal = normalize(in.normal), color = u.walls[min(4, int(in.seed * 5))].rgb;
        float sun = saturate(dot(normal, u.sun.xyz)), shadow = u.fade.w > 0.5 ? 1 : sunlit(u.shadow * float4(in.world, 1), 1 - sun, map);
        float base = in.roof > 0.5 ? (u.fade.w > 0.5 ? 0.62 : 1.0) : mix(0.80, 1.0, saturate(in.wall.y / max(12.0, in.height)));
        float3 lit = color * base * (u.ambient.rgb + u.light.rgb * sun * shadow);
        if (u.fade.w > 0.5) {
            lit += lamps(in.around, u) * color * 9;
            if (in.roof < 0.5) {
                float2 grid = in.wall / float2(5.2, 4.6), cell = floor(grid), part = fract(grid), wide = fwidth(grid);
                float key = hash(float3(cell, floor(in.seed * 9999))), delay = in.around.y + 0.02 + 0.09 * fract(key * 57.31);
                float on = step(key, 0.34) * smoothstep(0.0, 0.008, u.clock.x - delay);
                float2 edge = smoothstep(0.20 - wide, 0.20 + wide, part) * (1 - smoothstep(0.80 - wide, 0.80 + wide, part));
                // De loin, les fenêtres se fondent en une lueur moyenne au lieu de scintiller.
                float blur = saturate(max(wide.x, wide.y) * 1.3 - 0.35);
                float glow = mix(on * edge.x * edge.y, 0.34 * 0.36 * smoothstep(0.0, 0.06, u.clock.x - in.around.y - 0.03), blur);
                float3 warm = mix(float3(1.0, 0.50, 0.12), float3(1.0, 0.70, 0.28), fract(key * 13.7));
                glow *= 1 - in.far;
                lit = lit * (1 - 0.85 * saturate(glow)) + warm * glow * u.field.w;
            }
        }
        return float4(mix(lit, u.paper.rgb, in.far * 0.9 * (1 - u.eye.w)), 1);
    }

    // MARK: Arbres : deux cônes à six côtés, dessinés sans maillage

    struct Tree { packed_float2 place; float height; float seed; };
    struct TreeOut { float4 position [[position]]; float3 world; float3 normal; float seed [[flat]]; float4 around [[flat]]; float high; };

    static float3 tree_corner(uint id, thread float3 &normal, thread float &high) {
        uint cone = id / 18, side = (id % 18) / 3, corner = id % 3;
        float low = cone == 0 ? 0.12 : 0.46, top = cone == 0 ? 0.72 : 1.0, wide = cone == 0 ? 0.30 : 0.21;
        float a = float(side + (corner == 1 ? 1 : 0)) * M_PI_F / 3, middle = (float(side) + 0.5) * M_PI_F / 3;
        normal = normalize(float3(cos(middle), 0.42, sin(middle)));
        high = corner == 2 ? top : low;
        return corner == 2 ? float3(0, top, 0) : float3(cos(a) * wide, low, sin(a) * wide);
    }

    static float3 tree_place(uint id, Tree tree, float4 around, constant Uniforms &u, thread float3 &normal, thread float &high) {
        // Sur la planète, un arbre sur deux suffit : les chemins et les lacs restent visibles.
        float size = (u.eye.w > 0.5 && tree.seed > 0.5 ? 0.0 : 1.0) * grown(around.y + tree.seed * 0.03, u) * (1 - smoothstep(u.fade.x, u.fade.y, around.x)) * tree.height * u.fade.z;
        float3 corner = tree_corner(id, normal, high) * size;
        return put(float2(tree.place) + corner.xz, corner.y - (size < 0.01 ? 2 : 0), u);
    }

    vertex TreeOut tree_vertex(uint id [[vertex_id]], uint instance [[instance_id]], const device Tree *trees [[buffer(0)]], constant Uniforms &u [[buffer(1)]], texture2d<float> field [[texture(0)]]) {
        Tree tree = trees[instance];
        TreeOut out;
        float3 normal;
        out.around = about(tree.place, u, field);
        out.world = tree_place(id, tree, out.around, u, normal, out.high);
        out.position = u.view * float4(out.world, 1);
        out.normal = turn(tree.place, normal, u);
        out.seed = tree.seed;
        return out;
    }

    vertex float4 tree_shadow(uint id [[vertex_id]], uint instance [[instance_id]], const device Tree *trees [[buffer(0)]], constant Uniforms &u [[buffer(1)]], texture2d<float> field [[texture(0)]]) {
        float3 normal; float high;
        return u.shadow * float4(tree_place(id, trees[instance], about(trees[instance].place, u, field), u, normal, high), 1);
    }

    fragment float4 tree_fragment(TreeOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
        float3 color = mix(u.leaves[0].rgb, u.leaves[1].rgb, in.seed) * mix(0.82, 1.12, in.high);
        float3 lit = color * (u.ambient.rgb + u.light.rgb * saturate(dot(normalize(in.normal), u.sun.xyz)));
        if (u.fade.w > 0.5) lit += lamps(in.around, u) * float3(0.9, 0.62, 0.4);
        return float4(mix(lit, u.paper.rgb, smoothstep(u.fade.x, u.fade.y, in.around.x) * (1 - u.eye.w)), 1);
    }

    // MARK: Tracé

    struct RouteIn { float2 place [[attribute(0)]]; float2 side [[attribute(1)]]; float up [[attribute(2)]]; float time [[attribute(3)]]; };
    struct RouteOut { float4 position [[position]]; float3 normal; float time; float turned; };

    vertex RouteOut route_vertex(RouteIn in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
        RouteOut out;
        float width = u.clock.w;
        out.position = u.view * float4(put(in.place + in.side * width, (in.up + 1.15) * width * 0.8, u), 1);
        out.normal = turn(in.place, normalize(float3(in.side.x, in.up, in.side.y)), u);
        out.time = in.time;
        // Négatif de l'autre côté de la planète.
        float3 world = put(in.place, 0, u);
        out.turned = u.eye.w < 0.5 ? 1 : dot(normalize(world), normalize(u.eye.xyz - world)) - 0.04;
        return out;
    }

    static float4 painted(float3 normal, constant Uniforms &u) {
        if (u.fade.w > 0.5) return float4(u.routeColor.rgb * u.routeColor.w, 1);
        return float4(u.routeColor.rgb * (0.72 + 0.42 * saturate(dot(normalize(normal), u.sun.xyz))), 1);
    }

    fragment float4 route_fragment(RouteOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
        if (in.time > u.clock.x) discard_fragment();
        return painted(in.normal, u);
    }

    // Portion cachée par un bâtiment : elle se devine à travers.
    fragment float4 route_hidden(RouteOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
        if (in.time > u.clock.x || in.turned < 0) discard_fragment();
        return float4(painted(in.normal, u).rgb, 0.42);
    }

    // MARK: Boules : le coureur et les nuages

    struct Ball { float4 place; float4 color; }; // rayon ; intensité propre
    struct BallOut { float4 position [[position]]; float3 normal; float4 color [[flat]]; };

    vertex BallOut ball_vertex(uint id [[vertex_id]], uint instance [[instance_id]], const device Ball *balls [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
        const uint2 corners[6] = { {0, 0}, {1, 1}, {1, 0}, {0, 0}, {0, 1}, {1, 1} };
        uint2 cell = uint2((id / 6) % 28, id / 168) + corners[id % 6];
        float a = float(cell.x) / 28 * 2 * M_PI_F, b = float(cell.y) / 16 * M_PI_F;
        BallOut out;
        out.normal = float3(cos(a) * sin(b), cos(b), sin(a) * sin(b));
        out.position = u.view * float4(balls[instance].place.xyz + out.normal * balls[instance].place.w, 1);
        out.color = balls[instance].color;
        return out;
    }

    fragment float4 ball_fragment(BallOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
        float sun = dot(normalize(in.normal), u.sun.xyz) * 0.5 + 0.5;
        return float4(in.color.rgb * mix(0.74 + 0.30 * sun, 1.0, saturate(in.color.w)) * max(1.0, in.color.w), 1);
    }

    // MARK: Image finale

    struct Screen { float4 position [[position]]; float2 uv; };
    struct Finish { float4 top; float4 middle; float4 bottom; float4 halo; float4 disc; float4 options; };

    vertex Screen screen_vertex(uint id [[vertex_id]]) {
        float2 uv = float2((id << 1) & 2, id & 2);
        return { float4(uv.x * 2 - 1, 1 - uv.y * 2, 0, 1), uv };
    }

    // Fond de ciel : dégradé, et lueur autour de la planète.
    fragment float4 sky_fragment(Screen in [[stage_in]], constant Finish &f [[buffer(0)]]) {
        float3 color = in.uv.y < 0.55 ? mix(f.top.rgb, f.middle.rgb, smoothstep(0.0, 0.55, in.uv.y)) : mix(f.middle.rgb, f.bottom.rgb, smoothstep(0.55, 1.0, in.uv.y));
        float gap = (length((in.uv - f.disc.xy) * float2(1, f.disc.w)) - f.disc.z) / f.disc.z;
        return float4(mix(color, f.halo.rgb, f.halo.w * exp(-max(gap, 0.0) * 5)), 1);
    }

    fragment float4 bright_fragment(Screen in [[stage_in]], texture2d<float> image [[texture(0)]]) {
        float2 step = 1.0 / float2(image.get_width(), image.get_height());
        float3 sum = 0;
        for (int y = -1; y <= 1; y += 2) for (int x = -1; x <= 1; x += 2) {
            float3 c = min(image.sample(smooth, in.uv + float2(x, y) * step).rgb, 6.0);
            sum += c * smoothstep(0.55, 1.4, max(c.r, max(c.g, c.b)));
        }
        return float4(sum / 4, 1);
    }

    fragment float4 blur_fragment(Screen in [[stage_in]], constant float2 &way [[buffer(0)]], texture2d<float> image [[texture(0)]]) {
        const float weights[5] = { 0.2042, 0.1802, 0.1238, 0.0663, 0.0276 };
        float2 step = way / float2(image.get_width(), image.get_height());
        float3 sum = image.sample(smooth, in.uv).rgb * weights[0];
        for (int i = 1; i < 5; i++) sum += (image.sample(smooth, in.uv + step * i * 1.6).rgb + image.sample(smooth, in.uv - step * i * 1.6).rgb) * weights[i];
        return float4(sum, 1);
    }

    fragment float4 finish_fragment(Screen in [[stage_in]], constant Finish &f [[buffer(0)]], texture2d<float> image [[texture(0)]], texture2d<float> near [[texture(1)]], texture2d<float> wide [[texture(2)]]) {
        float3 color = image.sample(smooth, in.uv).rgb;
        if (f.options.x > 0) color += (near.sample(smooth, in.uv).rgb * 0.55 + wide.sample(smooth, in.uv).rgb * 0.60) * f.options.x;
        // Le haut et le bas se fondent dans la couleur du fond : les textes restent lisibles.
        float top = 1 - smoothstep(0.02, 0.24, in.uv.y), bottom = smoothstep(0.70, 0.90, in.uv.y);
        color = mix(color, f.top.rgb, top * f.options.y);
        color = mix(color, f.bottom.rgb, bottom * f.options.z);
        // Les fortes lumières s'arrondissent au lieu de saturer d'un coup.
        color = f.options.x > 0 ? 1 - exp(-color * 1.25) : color;
        color = saturate(color);
        // Un grain invisible évite les bandes dans les dégradés.
        float grain = fract(sin(dot(in.position.xy, float2(12.9898, 78.233))) * 43758.547) - 0.5;
        return float4(mix(color * 12.92, 1.055 * pow(color, 1 / 2.4) - 0.055, step(0.0031308, color)) + grain / 255, 1);
    }
    """
}
