#include <windows.h>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>

static float from_bits(std::uint32_t bits) {
    float value;
    std::memcpy(&value, &bits, sizeof(value));
    return value;
}

static std::uint32_t bits(float value) {
    std::uint32_t result;
    std::memcpy(&result, &value, sizeof(result));
    return result;
}

using FloatFn = float (__cdecl *)(float);
using DoubleFn = double (__cdecl *)(double);

static bool sample(const char* library, const char* label, bool use_sine, float angle) {
    const HMODULE module = LoadLibraryA(library);
    if (!module) {
        std::printf("%s %s unavailable\n", label, library);
        return false;
    }
    const auto fn = reinterpret_cast<FloatFn>(
        GetProcAddress(module, use_sine ? "sinf" : "cosf"));
    const auto double_fn = reinterpret_cast<DoubleFn>(
        GetProcAddress(module, use_sine ? "sin" : "cos"));
    if (!fn || !double_fn) {
        std::printf("%s %s float or double export unavailable\n", label, library);
        FreeLibrary(module);
        return false;
    }
    std::printf("%s %s f32=%08x f64_then_narrow=%08x\n", label, library,
        bits(fn(angle)), bits(static_cast<float>(double_fn(double(angle)))));
    FreeLibrary(module);
    return true;
}

int main() {
    const struct Case { const char* name; bool sine; std::uint32_t angle; } cases[] = {
        {"drum_miss_cos", false, 0x40570219},
        {"drum_spread_cos", false, 0x400f372b},
        {"drum_spread_sin", true, 0x400f372b},
        {"white_spread_cos", false, 0x3ff5c808},
        {"white_miss_cos", false, 0x407bf3ac},
        {"brass_spread_sin", true, 0x3f35cc36},
    };
    bool ucrt_available = true;
    for (const auto& c : cases) {
        // Volatile prevents the compiler replacing the test with precomputed constants.
        volatile float input = from_bits(c.angle);
        const float angle = input;
        const float ordinary = c.sine ? std::sin(angle) : std::cos(angle);
        const float narrowed = static_cast<float>(
            c.sine ? std::sin(double(angle)) : std::cos(double(angle)));
        std::printf("%s angle=%08x std_f32=%08x std_f64_then_narrow=%08x\n",
            c.name, c.angle, bits(ordinary), bits(narrowed));
        ucrt_available = sample("ucrtbase.dll", c.name, c.sine, angle) && ucrt_available;
        sample("msvcrt.dll", c.name, c.sine, angle);
    }
    return ucrt_available ? 0 : 1;
}
