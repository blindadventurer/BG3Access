// Standalone host for SE's Lua dialect: no game string cache or debugger.
#include "lua.h"
#include "lauxlib.h"
void NoStringCache(lua_State*, TString*) {}
lua_State* NewTestState() {
    auto* state = luaL_newstate();
    if (state) lua_setup_strcache(state, NoStringCache, NoStringCache);
    return state;
}
void nse_lua_report_handled_error(lua_State*) {}
#define luaL_newstate NewTestState
#include "lua.c"
