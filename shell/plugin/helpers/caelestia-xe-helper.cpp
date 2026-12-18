// Reads Intel Xe GPU render utilisation from the xe PMU.
// Needs CAP_PERFMON (or a permissive perf_event_paranoid) because perf_event_open is
// privileged; the installer grants it to this binary. Writes one integer percentage
// per second to stdout.

#include <linux/perf_event.h>
#include <sys/ioctl.h>
#include <sys/syscall.h>
#include <unistd.h>

#include <algorithm>
#include <cctype>
#include <cerrno>
#include <chrono>
#include <cmath>
#include <csignal>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <string>
#include <string_view>
#include <thread>
#include <unordered_map>
#include <utility>
#include <vector>

namespace {

constexpr std::uint64_t kEngineActiveTicks = 0x02;
constexpr std::uint64_t kEngineTotalTicks = 0x03;

constexpr unsigned kEventShift = 0;
constexpr unsigned kInstanceShift = 12;
constexpr unsigned kClassShift = 20;
constexpr unsigned kGtShift = 60;

constexpr int kRenderClass = 0;
constexpr int kMaxGts = 8;
constexpr int kMaxInstances = 16;

volatile std::sig_atomic_t g_quit = 0;

void onSignal(int signal) {
    (void)signal;
    g_quit = 1;
}

std::uint64_t makeConfig(std::uint64_t event, int engineClass, int instance, int gt) {
    return (event << kEventShift) | (static_cast<std::uint64_t>(instance) << kInstanceShift) |
           (static_cast<std::uint64_t>(engineClass) << kClassShift) | (static_cast<std::uint64_t>(gt) << kGtShift);
}

int openPerf(int type, std::uint64_t config, int groupFd) {
    perf_event_attr attr{};
    attr.type = type;
    attr.size = sizeof(attr);
    attr.config = config;
    attr.read_format = static_cast<std::uint64_t>(PERF_FORMAT_GROUP) | static_cast<std::uint64_t>(PERF_FORMAT_ID) |
                       static_cast<std::uint64_t>(PERF_FORMAT_TOTAL_TIME_ENABLED);
    return static_cast<int>(syscall(SYS_perf_event_open, &attr, -1, 0, groupFd, PERF_FLAG_FD_CLOEXEC));
}

bool readIntFile(const std::filesystem::path& path, int& value) {
    std::ifstream f(path);
    return static_cast<bool>(f >> value);
}

bool isValidPciSlot(std::string_view slot) {
    if (slot.size() != 12) {
        return false;
    }
    for (std::size_t i = 0; i < slot.size(); ++i) {
        if (i == 4 || i == 7) {
            if (slot[i] != ':') {
                return false;
            }
        } else if (i == 10) {
            if (slot[i] != '.') {
                return false;
            }
        } else if (!std::isxdigit(static_cast<unsigned char>(slot[i]))) {
            return false;
        }
    }
    return true;
}

std::string findXeDevice(std::string_view slotArg) {
    if (!slotArg.empty()) {
        std::string name = "xe_";
        for (const char c : slotArg) {
            name.push_back(c == ':' ? '_' : c);
        }
        return name;
    }

    std::error_code ec;
    for (const auto& entry : std::filesystem::directory_iterator("/sys/bus/event_source/devices", ec)) {
        std::error_code entryEc;
        if (!entry.is_directory(entryEc)) {
            continue;
        }
        const std::string entryName = entry.path().filename().string();
        if (entryName.starts_with("xe_")) {
            return entryName;
        }
    }
    return {};
}

struct OpenedFds {
    std::vector<int> fds;

    ~OpenedFds() {
        for (const int fd : fds) {
            ::close(fd);
        }
    }
};

std::uint64_t readU64(const char* bytes, std::size_t offset) {
    std::uint64_t value = 0;
    std::memcpy(&value, bytes + offset, sizeof(value));
    return value;
}

} // namespace

// NOLINTNEXTLINE(readability-function-cognitive-complexity, misc-const-correctness): CLI entry point
int main(int argc, char** argv) {
    const std::string slot = argc > 1 ? argv[1] : std::string();
    if (!slot.empty() && !isValidPciSlot(slot)) {
        std::cerr << "Invalid PCI address format\n";
        return 1;
    }

    const std::string device = findXeDevice(slot);
    if (device.empty()) {
        std::cerr << "No xe PMU device found\n";
        return 1;
    }
    const std::filesystem::path deviceDir = std::filesystem::path("/sys/bus/event_source/devices") / device;
    std::error_code dirEc;
    if (!std::filesystem::exists(deviceDir, dirEc) || !std::filesystem::is_directory(deviceDir, dirEc)) {
        std::cerr << "xe PMU device directory does not exist\n";
        return 1;
    }
    int perfType = -1;
    if (!readIntFile(deviceDir / "type", perfType) || perfType < 0) {
        std::cerr << "Cannot read xe PMU type\n";
        return 1;
    }

    std::vector<std::pair<std::uint64_t, std::uint64_t>> configs;
    for (int gt = 0; gt < kMaxGts; ++gt) {
        for (int instance = 0; instance < kMaxInstances; ++instance) {
            const auto activeConfig = makeConfig(kEngineActiveTicks, kRenderClass, instance, gt);
            const int probe = openPerf(perfType, activeConfig, -1);
            if (probe < 0) {
                break;
            }
            close(probe);
            configs.emplace_back(activeConfig, makeConfig(kEngineTotalTicks, kRenderClass, instance, gt));
        }
    }
    if (configs.empty()) {
        std::cerr << "No xe render engines found\n";
        return 1;
    }

    int groupFd = -1;
    std::unordered_map<std::uint64_t, std::uint64_t> idToConfig;
    std::vector<std::pair<std::uint64_t, std::uint64_t>> opened; // active id, total id
    OpenedFds openedFds;
    for (const auto& [activeConfig, totalConfig] : configs) {
        const auto addEvent = [&](std::uint64_t config, std::uint64_t& id) {
            const int fd = openPerf(perfType, config, groupFd);
            if (fd < 0) {
                return false;
            }
            if (groupFd < 0) {
                groupFd = fd;
            }
            if (ioctl(fd, PERF_EVENT_IOC_ID, &id) < 0) {
                close(fd);
                if (groupFd == fd) {
                    groupFd = -1;
                }
                return false;
            }
            openedFds.fds.push_back(fd);
            idToConfig.emplace(id, config);
            return true;
        };

        std::uint64_t activeId = 0;
        std::uint64_t totalId = 0;
        if (addEvent(activeConfig, activeId) && addEvent(totalConfig, totalId)) {
            opened.emplace_back(activeConfig, totalConfig);
        }
    }
    if (groupFd < 0 || opened.empty()) {
        std::cerr << "perf_event_open failed (CAP_PERFMON required): " << std::strerror(errno) << "\n";
        return 1;
    }

    constexpr std::size_t kValueBytes = sizeof(std::uint64_t) * 2;
    const std::size_t needed = sizeof(std::uint64_t) * 2 + kValueBytes * idToConfig.size();
    std::vector<char> buffer(needed);
    std::size_t bytesRead = 0;

    const auto readGroup = [&] {
        ssize_t bytes = -1;
        do {
            bytes = ::read(groupFd, buffer.data(), buffer.size());
        } while (bytes < 0 && errno == EINTR);
        if (bytes < 0 || static_cast<std::size_t>(bytes) < sizeof(std::uint64_t) * 2) {
            return false;
        }
        bytesRead = static_cast<std::size_t>(bytes);
        return true;
    };

    const auto collectCurrent = [&] {
        std::unordered_map<std::uint64_t, std::uint64_t> current;
        const std::uint64_t count = readU64(buffer.data(), 0);
        const std::size_t available = (bytesRead - sizeof(std::uint64_t) * 2) / kValueBytes;
        const std::uint64_t limit = std::min<std::uint64_t>(count, available);
        for (std::uint64_t i = 0; i < limit; ++i) {
            const std::size_t offset = sizeof(std::uint64_t) * 2 + static_cast<std::size_t>(i) * kValueBytes;
            const std::uint64_t value = readU64(buffer.data(), offset);
            const std::uint64_t id = readU64(buffer.data(), offset + sizeof(std::uint64_t));
            if (const auto it = idToConfig.find(id); it != idToConfig.end()) {
                current[it->second] = value;
            }
        }
        return current;
    };

    if (!readGroup()) {
        std::cerr << "Failed to read xe perf group\n";
        return 1;
    }
    auto previous = collectCurrent();

    std::signal(SIGTERM, onSignal);
    std::signal(SIGINT, onSignal);

    while (!g_quit) {
        for (int i = 0; i < 10 && !g_quit; ++i) {
            std::this_thread::sleep_for(std::chrono::milliseconds(100));
        }
        if (g_quit || !readGroup()) {
            break;
        }
        auto current = collectCurrent();

        std::uint64_t activeTicks = 0;
        std::uint64_t totalTicks = 0;
        for (const auto& [activeConfig, totalConfig] : opened) {
            const auto activePrev = previous.find(activeConfig);
            const auto totalPrev = previous.find(totalConfig);
            const auto activeCur = current.find(activeConfig);
            const auto totalCur = current.find(totalConfig);
            if (activePrev == previous.end() || totalPrev == previous.end() || activeCur == current.end() ||
                totalCur == current.end()) {
                continue;
            }
            if (activeCur->second < activePrev->second || totalCur->second < totalPrev->second) {
                continue;
            }
            activeTicks += activeCur->second - activePrev->second;
            totalTicks += totalCur->second - totalPrev->second;
        }
        previous = std::move(current);

        if (totalTicks == 0) {
            continue;
        }
        const double usage = 100.0 * static_cast<double>(activeTicks) / static_cast<double>(totalTicks);
        const auto percent = static_cast<std::uint64_t>(std::lround(std::clamp(usage, 0.0, 100.0)));
        std::cout << percent << '\n' << std::flush;
    }
    return 0;
}
