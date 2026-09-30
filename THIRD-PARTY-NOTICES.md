# Wrath Access navigation

The world exploration cursor, scanner controls and audio design are an altered
Lua/C++ port of [Wrath Access](https://github.com/bradjrenshaw/wotr-access),
copyright 2026 Bradley Renshaw. The WAV assets in `assets/world-navigation/audio`
are copied from that project's `assets/audio` directory. The original zlib notice
is preserved in [LICENSE-wotr.txt](assets/world-navigation/LICENSE-wotr.txt) and
travels with the packaged and installed sound assets.

BG3 adapters, native input ownership and the native stereo mixer were written for
this project. The altered port uses BG3's sight data, navigation surfaces and
client input controller in place of WotR's Unity/game APIs.
