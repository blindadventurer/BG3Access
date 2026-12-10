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

# Radar opening whistle

`assets/world-navigation/audio/radar/open-ahead.wav`, `open-side.wav` and `open-behind.wav`
are rendered from the radar's second voice (`Whistle`) in
`Poe2Accessibility/Services/Audio/RadarSynth.cs` of
[poe2-access](https://github.com/Ali-Bueno/poe2-access) by Ali-Bueno, at release
v2026.11.29-3, levelled to the wall tones. That repository carries no licence: these files
are in a local test build only, until its author has been asked.
