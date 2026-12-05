// A stand-in prism.dll for speech tests. Its backend behaves like ZDSR without a
// braille display: speech succeeds, braille fails, and output() reports the braille
// failure after speaking, as Prism's screen-reader backends do.
#include <prism.h>
#include <atomic>

struct PrismContext { int unused; };
struct PrismBackend { int unused; };

namespace {
PrismContext context;
PrismBackend backend;
std::atomic<int> creates, frees, speaks, brailles, outputs, stops;
std::atomic<PrismError> speakResult{PRISM_OK};

PrismError Speak()
{
    ++speaks;
    return speakResult.load();
}
PrismError Braille()
{
    ++brailles;
    return PRISM_ERROR_INTERNAL;
}
}

extern "C" {
// Test control, read by the test through GetProcAddress.
struct FakePrismCounts { int Creates, Frees, Speaks, Brailles, Outputs, Stops; };
__declspec(dllexport) void fake_prism_counts(FakePrismCounts* counts)
{
    *counts = {creates, frees, speaks, brailles, outputs, stops};
}
__declspec(dllexport) void fake_prism_set_speak_result(PrismError result) { speakResult = result; }

PrismContext* PRISM_CALL prism_init(PrismConfig*) { return &context; }
void PRISM_CALL prism_shutdown(PrismContext*) {}
PrismBackend* PRISM_CALL prism_registry_create_best(PrismContext*)
{
    ++creates;
    return &backend;
}
void PRISM_CALL prism_backend_free(PrismBackend*) { ++frees; }
const char* PRISM_CALL prism_backend_name(PrismBackend*) { return "Fake"; }
uint64_t PRISM_CALL prism_backend_get_features(PrismBackend*)
{
    return PRISM_BACKEND_SUPPORTS_SPEAK | PRISM_BACKEND_SUPPORTS_BRAILLE
        | PRISM_BACKEND_SUPPORTS_OUTPUT | PRISM_BACKEND_SUPPORTS_STOP;
}
PrismError PRISM_CALL prism_backend_speak(PrismBackend*, const char*, bool) { return Speak(); }
PrismError PRISM_CALL prism_backend_braille(PrismBackend*, const char*) { return Braille(); }
PrismError PRISM_CALL prism_backend_output(PrismBackend*, const char*, bool)
{
    ++outputs;
    if (auto result = Speak(); result != PRISM_OK) return result;
    return Braille();
}
PrismError PRISM_CALL prism_backend_stop(PrismBackend*)
{
    ++stops;
    return PRISM_OK;
}
const char* PRISM_CALL prism_error_string(PrismError error)
{
    return error == PRISM_OK ? "ok" : "fake error";
}
}
