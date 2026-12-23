#pragma once
// Steam hotfix variants keep the same game version but move code. Locate the
// training entry points by unique function signatures instead of fixed RVAs.
// Signatures must not contain RIP-relative displacements or absolute addresses:
// a hotfix that moves any called function rewrites those bytes even when the
// surrounding instructions are unchanged.
#include <windows.h>
#include <cstdint>
#include <cstring>

// 24B: two adjacent thunks (lea rax,[rcx+0x190]; ret / lea rax,[rcx+0x250]; ret).
// Verified unique on the supported game builds (see game.json).
static const unsigned char kSigGameInfoGetter[] = {
    0x48,0x8d,0x81,0x90,0x01,0x00,0x00,0xc3,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,0xcc,
    0x48,0x8d,0x81,0x50,0x02,0x00,0x00,0xc3};

// 40B: function prologue up to the first call; the call displacement is excluded.
// Verified unique on the supported game builds (see game.json).
static const unsigned char kSigMonsterInitialize[] = {
    0x48,0x8b,0xc4,0x55,0x48,0x8d,0xa8,0x78,0xfd,0xff,0xff,0x48,0x81,0xec,0x80,0x03,
    0x00,0x00,0x48,0x89,0x58,0x10,0x48,0x89,0x70,0x18,0x48,0x8b,0xf1,0x48,0x8d,0x4d,
    0x80,0x48,0x89,0x78,0xf0};

// 24B prologue + "mov rax,[rip+disp32]" (7B, displacement excluded) + 15B tail.
// The tail stops before the next instruction's displacement byte.
static const unsigned char kSigMonsterAiStartPrefix[] = {
    0x48,0x89,0x5c,0x24,0x18,0x55,0x56,0x57,0x41,0x54,0x41,0x56,0x48,0x8d,0x6c,0x24,
    0xc9,0x48,0x81,0xec,0xe0,0x00,0x00,0x00};
static constexpr size_t kMonsterAiStartGap = 7;
static const unsigned char kSigMonsterAiStartTail[] = {
    0x48,0x33,0xc4,0x48,0x89,0x45,0x27,0x45,0x33,0xe4,0x48,0x8b,0xd9,0x4c,0x39,0xa1};

inline uintptr_t DarkerLabFindUniqueSignature(const unsigned char* sig, size_t size) {
    const auto base = reinterpret_cast<uintptr_t>(GetModuleHandleW(nullptr));
    const auto dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    const auto nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
    const auto section = IMAGE_FIRST_SECTION(nt);
    uintptr_t found = 0;
    for (unsigned i = 0; i < nt->FileHeader.NumberOfSections; ++i) {
        const auto& s = section[i];
        if (!(s.Characteristics & IMAGE_SCN_MEM_EXECUTE) || s.Misc.VirtualSize < size) continue;
        const auto begin = reinterpret_cast<const unsigned char*>(base + s.VirtualAddress);
        const auto last = begin + s.Misc.VirtualSize - size;
        for (auto p = begin; p <= last;) {
            p = static_cast<const unsigned char*>(memchr(p, sig[0], size_t(last - p) + 1));
            if (!p) break;
            if (memcmp(p, sig, size) == 0) {
                if (found) return 0;
                found = reinterpret_cast<uintptr_t>(p);
            }
            ++p;
        }
    }
    return found;
}

// Two-part match with a variable-length gap in between (RIP displacement).
inline uintptr_t DarkerLabFindUniqueTwoPart(const unsigned char* prefix, size_t prefixSize,
                                            size_t gap, const unsigned char* tail, size_t tailSize) {
    const auto base = reinterpret_cast<uintptr_t>(GetModuleHandleW(nullptr));
    const auto dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    const auto nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
    const auto section = IMAGE_FIRST_SECTION(nt);
    const size_t need = prefixSize + gap + tailSize;
    uintptr_t found = 0;
    for (unsigned i = 0; i < nt->FileHeader.NumberOfSections; ++i) {
        const auto& s = section[i];
        if (!(s.Characteristics & IMAGE_SCN_MEM_EXECUTE) || s.Misc.VirtualSize < need) continue;
        const auto begin = reinterpret_cast<const unsigned char*>(base + s.VirtualAddress);
        const auto last = begin + s.Misc.VirtualSize - need;
        for (auto p = begin; p <= last;) {
            p = static_cast<const unsigned char*>(memchr(p, prefix[0], size_t(last - p) + 1));
            if (!p) break;
            if (memcmp(p, prefix, prefixSize) == 0 && memcmp(p + prefixSize + gap, tail, tailSize) == 0) {
                if (found) return 0;
                found = reinterpret_cast<uintptr_t>(p);
            }
            ++p;
        }
    }
    return found;
}

inline uintptr_t DarkerLabFindMonsterAiStart() {
    return DarkerLabFindUniqueTwoPart(kSigMonsterAiStartPrefix, sizeof(kSigMonsterAiStartPrefix),
                                      kMonsterAiStartGap, kSigMonsterAiStartTail, sizeof(kSigMonsterAiStartTail));
}

inline bool DarkerLabSignaturesMatch() {
    return DarkerLabFindUniqueSignature(kSigGameInfoGetter, sizeof(kSigGameInfoGetter)) != 0 &&
           DarkerLabFindUniqueSignature(kSigMonsterInitialize, sizeof(kSigMonsterInitialize)) != 0 &&
           DarkerLabFindMonsterAiStart() != 0;
}
