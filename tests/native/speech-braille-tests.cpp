// Runs the speech service against fake-prism.cpp, built as prism.dll beside this test.
// A braille failure must neither stop the utterance nor mark the backend failed;
// a speech failure must still discard the backend so the next request reselects it.
#define WIN32_LEAN_AND_MEAN
#include <Windows.h>
#include <prism.h>
#include "Speech.h"
#include <chrono>
#include <functional>
#include <iostream>
#include <stdexcept>
#include <string>
#include <thread>
using namespace bg3se::speech;

struct FakePrismCounts { int Creates, Frees, Speaks, Brailles, Outputs, Stops; };
using CountsFn = void (*)(FakePrismCounts*);
using SetSpeakResultFn = void (*)(PrismError);

void require(bool value, char const* message)
{
    if (!value) throw std::runtime_error(message);
}

int main()
{
    try {
        std::wstring path(MAX_PATH, L'\0');
        path.resize(GetModuleFileNameW(nullptr, path.data(), static_cast<DWORD>(path.size())));
        path.resize(path.find_last_of(L"\\/") + 1);
        // The service loads this same module by path; the handle exposes its counters.
        auto module = LoadLibraryW((path + L"prism.dll").c_str());
        require(module, "fake prism.dll beside the test");
        auto counts = reinterpret_cast<CountsFn>(GetProcAddress(module, "fake_prism_counts"));
        auto setSpeakResult = reinterpret_cast<SetSpeakResultFn>(GetProcAddress(module, "fake_prism_set_speak_result"));
        require(counts && setSpeakResult, "fake prism test exports");

        FakePrismCounts c{};
        auto waitFor = [&](std::function<bool(Status const&)> done) {
            auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(10);
            Status status;
            do {
                std::this_thread::sleep_for(std::chrono::milliseconds(10));
                counts(&c);
                status = GetStatus();
            } while (!done(status) && std::chrono::steady_clock::now() < deadline);
            return status;
        };

        for (auto text : {"one", "two", "three"}) require(Speak(text, false), "speech queued");
        auto status = waitFor([&](Status const& s) { return c.Brailles == 3 && s.Pending == 0; });
        std::cout << "braille failing: state=" << status.State << " error=" << status.Error
                  << " creates=" << c.Creates << " stops=" << c.Stops << '\n';
        require(c.Speaks == 3 && c.Brailles == 3, "every utterance spoken, then brailled");
        require(status.State == "ready" && status.Error.empty() && status.Backend == "Fake",
            "braille failure leaves the backend ready");
        require(c.Stops == 0 && c.Creates == 1 && c.Frees == 0, "braille failure neither stops speech nor reselects");

        setSpeakResult(PRISM_ERROR_BACKEND_NOT_AVAILABLE);
        require(Speak("four", false), "speech queued");
        status = waitFor([&](Status const& s) { return c.Frees == 1 && s.State == "error"; });
        require(status.State == "error" && !status.Error.empty(), "speech failure reported");
        require(c.Stops == 1 && c.Frees == 1 && c.Brailles == 3, "speech failure discards the backend, without braille");

        setSpeakResult(PRISM_OK);
        require(Speak("five", false), "speech queued");
        status = waitFor([&](Status const& s) { return c.Brailles == 4 && s.State == "ready"; });
        require(status.State == "ready" && c.Creates == 2, "next request reselects the backend");

        Shutdown();
        require(GetStatus().State == "stopped", "worker shutdown");
        std::cout << "Braille checks passed.\n";
        return 0;
    } catch (std::exception const& e) {
        Shutdown();
        std::cerr << e.what() << '\n';
        return 1;
    }
}
