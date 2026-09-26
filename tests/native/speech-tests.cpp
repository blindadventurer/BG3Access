#include "Speech.h"
#include "SpeechQueue.h"
#include <chrono>
#include <iostream>
#include <stdexcept>
#include <thread>
using namespace bg3se::speech;

void require(bool value, char const* message) {
    if (!value) throw std::runtime_error(message);
}
int main(int argc, char** argv) {
    try {
        Queue queue;
        Command command{};
        queue.Push({CommandType::Speak, "first"});
        queue.Push({CommandType::Speak, "second"});
        require(queue.Pop(command) && command.Text == "first", "FIFO ordering");
        queue.Push({CommandType::Speak, "interrupt", true});
        require(queue.Size() == 1 && queue.Pop(command) && command.Text == "interrupt", "interrupt drops pending speech");
        for (int i = 0; i < 256; ++i) require(queue.Push({CommandType::Speak, "queued"}), "queue capacity");
        require(!queue.Push({CommandType::Speak, "overflow"}), "queue must be bounded");
        queue.Push({CommandType::Stop, {}});
        require(queue.Size() == 1 && queue.Pop(command) && command.Type == CommandType::Stop, "stop survives full queue");
        queue.Push({CommandType::Speak, "stale"});
        queue.Push({CommandType::Refresh, {}});
        require(queue.Size() == 1 && queue.Pop(command) && command.Type == CommandType::Refresh, "refresh clears old backend work");
        require(!Speak("") && !Speak(std::string(65537, 'x')) && !Speak(std::string("a\0b", 3)), "invalid text rejected");
        Stop();
        require(GetStatus().State == "idle", "unused stop must not start worker");
        Refresh();
        auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(10);
        Status status;
        do {
            std::this_thread::sleep_for(std::chrono::milliseconds(20));
            status = GetStatus();
        } while (status.State == "initializing" && std::chrono::steady_clock::now() < deadline);
        std::cout << "state=" << status.State << " backend=" << status.Backend << " error=" << status.Error << '\n';
        bool missing = argc > 1 && std::string_view(argv[1]) == "missing";
        Shutdown();
        require(status.State == (missing ? "error" : "ready"), "backend initialization result");
        require(missing ? !status.Error.empty() : !status.Backend.empty(), "backend diagnostic");
        require(GetStatus().State == "stopped" && !Speak("after shutdown"), "worker shutdown and rejection");
        std::cout << "Speech checks passed; no utterance sent.\n";
        return 0;
    } catch (std::exception const& e) {
        Shutdown();
        std::cerr << e.what() << '\n';
        return 1;
    }
}
