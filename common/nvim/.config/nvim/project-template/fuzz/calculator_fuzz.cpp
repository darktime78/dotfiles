// libFuzzer target: random byte strings become calculator operations. AddressSanitizer and
// UBSan stop at the first problem (signed overflow, division trap, bad memory access) and
// libFuzzer saves the input that caused it.
//   <leader>mz        build the fuzz preset and fuzz (Neovim)
//   <leader>mZ        the inputs it found: reproduce, minimize, debug in GDB
//   by hand           cmake --preset fuzz && cmake --build --preset fuzz
//                     build/fuzz/calculator_fuzz -max_total_time=60 fuzz/corpus/calculator_fuzz
// Seeds (starting inputs): fuzz/corpus/calculator_fuzz/. More targets: fuzz/<name>_fuzz.cpp.
#include <cstddef>
#include <cstdint>
#include <cstring>

#include "demo/calculator.hpp"

namespace {

// the next 8 bytes as a number (fewer at the end of the input)
std::int64_t take(const std::uint8_t*& data, std::size_t& size) {
    std::int64_t value = 0;
    const std::size_t n = size < sizeof value ? size : sizeof value;
    std::memcpy(&value, data, n);
    data += n;
    size -= n;
    return value;
}

}  // namespace

extern "C" int LLVMFuzzerTestOneInput(const std::uint8_t* data, std::size_t size) {
    demo::Calculator calc;
    while (size > 0) {
        const std::uint8_t op = *data++;
        --size;
        const std::int64_t a = take(data, size);
        const std::int64_t b = take(data, size);
        switch (op % 6) {
            case 0:
                (void)calc.add(a, b);
                break;
            case 1:
                (void)calc.divide(a, b);
                break;
            case 2:
                (void)calc.factorial(static_cast<unsigned>(a) % 64);
                break;
            case 3:
                calc.push(a);
                break;
            case 4:
                (void)calc.sum();
                break;
            default: {
                // both ways of counting primes must agree
                const auto limit = static_cast<std::size_t>(a) % 4096;
                if (calc.count_primes_naive(limit) != calc.count_primes_sieve(limit)) {
                    __builtin_trap();
                }
                break;
            }
        }
    }
    return 0;
}
