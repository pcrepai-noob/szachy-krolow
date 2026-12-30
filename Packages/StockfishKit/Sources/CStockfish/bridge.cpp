#include "bridge.h"

#include <cerrno>
#include <cstdio>
#include <cstring>
#include <fcntl.h>
#include <iostream>
#include <mutex>
#include <streambuf>
#include <thread>
#include <unistd.h>

#include "stockfish/attacks.h"
#include "stockfish/misc.h"
#include "stockfish/position.h"
#include "stockfish/tune.h"
#include "stockfish/uci.h"

namespace {

bool write_all(int fd, const char* data, std::size_t size) {
    while (size > 0) {
        const auto written = write(fd, data, size);
        if (written < 0 && errno == EINTR)
            continue;
        if (written <= 0)
            return false;
        data += written;
        size -= static_cast<std::size_t>(written);
    }
    return true;
}

class PipeInput final : public std::streambuf {
public:
    explicit PipeInput(int fd) : fd_(fd) {}

private:
    int_type underflow() override {
        ssize_t size;
        do {
            size = read(fd_, buffer_, sizeof(buffer_));
        } while (size < 0 && errno == EINTR);
        if (size <= 0)
            return traits_type::eof();
        setg(buffer_, buffer_, buffer_ + size);
        return traits_type::to_int_type(*gptr());
    }

    int fd_;
    char buffer_[4096];
};

class PipeOutput final : public std::streambuf {
public:
    explicit PipeOutput(int fd) : fd_(fd) {}

private:
    std::streamsize xsputn(const char* data, std::streamsize size) override {
        return write_all(fd_, data, static_cast<std::size_t>(size)) ? size : 0;
    }

    int_type overflow(int_type value) override {
        if (traits_type::eq_int_type(value, traits_type::eof()))
            return traits_type::not_eof(value);
        const char byte = traits_type::to_char_type(value);
        return write_all(fd_, &byte, 1) ? value : traits_type::eof();
    }

    int fd_;
};

struct Runtime {
    std::mutex commands;
    int input[2] = {-1, -1};
    int output[2] = {-1, -1};
    FILE* reader = nullptr;
    std::thread worker;

    int start() {
        std::lock_guard lock(commands);
        if (worker.joinable())
            return 1;
        if (pipe(input) != 0 || pipe(output) != 0) {
            close_pipes();
            return -1;
        }
        for (const int fd : {input[0], input[1], output[0], output[1]})
            fcntl(fd, F_SETFD, FD_CLOEXEC);
        // Avoid changing the host process's SIGPIPE disposition.
        fcntl(input[1], F_SETNOSIGPIPE, 1);
        fcntl(output[1], F_SETNOSIGPIPE, 1);
        reader = fdopen(output[0], "r");
        if (!reader) {
            close_pipes();
            return -1;
        }
        try {
            worker = std::thread([this] { run(); });
        } catch (...) {
            close_pipes();
            return -1;
        }
        return 1;
    }

    int send(const char* command) {
        if (!command)
            return -1;
        std::lock_guard lock(commands);
        if (input[1] < 0)
            return -1;
        return write_all(input[1], command, std::strlen(command))
            && write_all(input[1], "\n", 1) ? 1 : -1;
    }

    void run() {
        PipeInput in(input[0]);
        PipeOutput out(output[1]);
        auto* previousIn = std::cin.rdbuf(&in);
        auto* previousOut = std::cout.rdbuf(&out);
        try {
            Stockfish::Attacks::init();
            Stockfish::Position::init();
            char name[] = "StockfishKit";
            char* argv[] = {name, nullptr};
            Stockfish::UCIEngine engine(Stockfish::CommandLine(1, argv));
            Stockfish::Tune::init(engine.engine_options());
            engine.loop();
        } catch (...) {
            // Closing the output pipe below wakes the Swift reader with EOF.
        }
        std::cout.rdbuf(previousOut);
        std::cin.rdbuf(previousIn);
        close(input[0]);
        input[0] = -1;
        close(output[1]);
        output[1] = -1;
    }

    void close_pipes() {
        if (reader) {
            fclose(reader);
            reader = nullptr;
            output[0] = -1;
        }
        for (int* fd : {&input[0], &input[1], &output[0], &output[1]}) {
            if (*fd >= 0)
                close(*fd);
            *fd = -1;
        }
    }

    ~Runtime() {
        if (worker.joinable()) {
            send("quit");
            worker.join();
        }
        close_pipes();
    }
};

Runtime& runtime() {
    static Runtime instance;
    return instance;
}

} // namespace

int sf_start(void) { return runtime().start(); }
int sf_send(const char* command) { return runtime().send(command); }

int sf_read_line(char* buffer, int capacity) {
    if (!buffer || capacity < 2 || !runtime().reader)
        return -1;
    if (!fgets(buffer, capacity, runtime().reader))
        return ferror(runtime().reader) ? -1 : 0;
    return static_cast<int>(std::strlen(buffer));
}
