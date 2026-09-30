#include "GraphValue.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>

static void Check(bool success, char const* message)
{
    if (!success) { std::fprintf(stderr, "%s\n", message); std::exit(1); }
}

int main()
{
    using bg3se::graph::ReadNullableBoolean;
    // Captured crash value: HasValue=true, Value=false. It is not address 1.
    Check(ReadNullableBoolean(reinterpret_cast<void*>(uintptr_t{1})) == false,
        "captured unchecked IsChecked storage must decode without dereferencing address 1");
    Check(!ReadNullableBoolean(nullptr).has_value(), "null checkbox state must stay indeterminate");
    for (bool checked : {false, true}) {
        Noesis::Nullable<bool> value(checked);
        void* slot{};
        // Same inline layout used by SDK ValueStorageManagerImpl<T>::Construct.
        std::memcpy(&slot, &value, sizeof(value));
        Check(ReadNullableBoolean(slot) == checked, "SDK nullable checkbox must round-trip its stored state");
    }
    std::puts("4 native graph value checks passed");
}
