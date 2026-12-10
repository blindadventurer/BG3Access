#include "NavigationInput.h"
#include "NavigationAudio.h"
#include "WorldAction.h"
#include <filesystem>
#include <fstream>
#include <array>
#include <iostream>
#include <limits>
#include <stdexcept>
using bg3se::navigation::Input;
namespace audio=bg3se::navigation::audio;
void Check(bool value,char const* message) { if(!value) throw std::runtime_error(message); }
// Stand-ins for the game's pointer hit (GameDefinitions/Picking.h), same field names.
struct Vec3 { float x{},y{},z{}; bool operator==(Vec3 const&) const=default; };
struct Hit {
    Vec3 CharacterPosition,DeadCharacterPosition,ItemPosition,TooltipPosition;
    uint64_t Character{},DeadCharacter{},Item{},Tooltip{},GameObject{},field_58{}; uint8_t Flags{};
};
struct Hover {
    std::array<Hit,2> Inner;
    Vec3 PlaceablePosition,PlaceableNormal,Position,Normal,SceneryPosition,SceneryNormal,WorldPosition,WorldNormal;
    uint64_t PlaceableObject{},PlaceableEntity{},AiGridTile{}; float PlaceableFraction{},Fraction{},SceneryFraction{};
    uint8_t field_154_Flags{};
};
int main(int argc,char** argv) {
    try {
        Input input; Input::Bindings bindings{};
        bindings[26]=bindings[26+512]=bindings[54+1024]=true;
        auto time=Input::Time{};
        auto press=[&](int key,int mods=0,bool repeat=false){return input.Process(key,true,repeat,mods,time);};
        auto release=[&](int key,int mods=0){return input.Process(key,false,false,mods,time);};
        namespace action=bg3se::navigation::action;
        Check(action::PadMoveRoute(27,true)&&!action::PadMoveRoute(26,true),"pad movement follows the game's controller mode");
        Check(!action::PadMoveRoute(27,false),"pad object actions keep their own evaluation");
        { uint8_t flags=27; { action::ScopedClear<uint8_t> pointer(flags,action::ControllerMode); Check(flags==26,"evaluation sees pointer mode"); flags|=0x40; }
          Check(flags==(27|0x40),"controller mode restored, other changes kept"); }
        // One hover rule for ActAt and WriteHover: an item is never a character.
        Check(action::ClassifyHit(false,false)==action::HitKind::Item&&action::ClassifyHit(false,true)==action::HitKind::Item,
            "anything without a character component is an item");
        Check(action::ClassifyHit(true,true)==action::HitKind::Corpse&&action::ClassifyHit(true,false)==action::HitKind::Character,
            "a character is a corpse or alive");
        { Hover hover{}; Vec3 at{1,2,3};
          hover.Inner[0].Character=hover.Inner[1].Item=99; hover.PlaceableObject=99; hover.AiGridTile=7; hover.field_154_Flags=4;
          action::PlaceHover(hover,at);
          Check(hover.Inner[0].Character==0&&hover.Inner[1].Item==0&&hover.PlaceableObject==0,"the former hit is cleared");
          Check(hover.Position==at&&hover.WorldPosition==at&&hover.SceneryPosition==at&&hover.Normal==Vec3{0,1,0}&&hover.Fraction==1,
              "every position is the point");
          Check(hover.AiGridTile==7&&hover.field_154_Flags==4,"the game's validity metadata is left to the tile");
          action::AimHover(hover,uint64_t{5},at,action::HitKind::Item);
          Check(hover.Inner[0].Item==5&&hover.Inner[0].Tooltip==5&&hover.Inner[0].Character==0&&hover.Inner[0].Flags==1
              &&hover.Inner[0].ItemPosition==at&&hover.PlaceableEntity==5&&hover.PlaceableObject==0,"an item hit names the item");
          Check(hover.Inner[1].Item==5&&hover.Inner[1].GameObject==5,"both slots carry the hit");
          action::PlaceHover(hover,at); action::AimHover(hover,uint64_t{6},at,action::HitKind::Corpse);
          Check(hover.Inner[0].DeadCharacter==6&&hover.Inner[0].Tooltip==0&&hover.Inner[0].Flags==2&&hover.PlaceableEntity==0,
              "a corpse hit names only the corpse");
          action::PlaceHover(hover,at); action::AimHover(hover,uint64_t{7},at,action::HitKind::Character);
          // Flags is bit 0 item, bit 1 character (bg3_dx11.exe 0x141c44a81, 2026-12-09): a living
          // character is 2, as a corpse is; the handle tells the two apart.
          Check(hover.Inner[0].Character==7&&hover.Inner[0].Tooltip==7&&hover.Inner[0].Item==0&&hover.Inner[0].Flags==2
              &&hover.PlaceableObject==7&&hover.PlaceableEntity==7,"a living character carries the tooltip too, kind 2"); }
        Check(!press(26),"inactive world key passes");
        input.Publish("world/A",bindings,time);
        Check(!press(26,0,true)&&input.Held(time).empty(),"cannot steal a key already held by the game");
        Check(!release(26),"game release passes");
        Check(press(26)&&input.Held(time)==std::vector<int>{26},"world holds exact movement chord");
        Check(input.Poll(time)->Chord==26,"world press queued");
        press(225,1); Check(input.Held(time).empty(),"modifier change stops former movement");
        Check(press(26,1,true)&&!input.Poll(time),"modifier change cannot manufacture a Shift step");
        release(26,1); release(225); Check(press(26,1),"fresh Shift chord captured");
        input.Reset(); input.Publish("world/menu",bindings,time);
        Check(input.Held(time).empty()&&press(26,1,true)&&!input.Poll(time),"held world key cannot cross a context");
        Check(release(26),"captured release stays consumed after reset");
        Check(!press(54)&&!release(54),"bare comma remains separate from Ctrl floor command");
        Check(press(54,2)&&input.Poll(time)->Chord==54+1024,"Ctrl floor chord captured"); release(54);
        Check(!press(54,3)&&!release(54),"extra modifiers do not match");
        input.WindowFocus(false); Check(!input.Available()&&!input.Publish("world/A",bindings,time),"background input unavailable");
        input.WindowFocus(true); input.Publish("world/A",bindings,time); press(26);
        time+=Input::Lease; Check(input.Held(time).empty()&&!input.Poll(time),"expired lease clears held movement and commands");
        Check(release(26),"expiry preserves release ownership");
        input.ControllerInput(); Check(!input.Available(),"controller yields navigation");
        Check(!press(26)&&input.Available(),"fresh keyboard press wakes mode without stealing wake press"); release(26);
        input.Publish("world/A",bindings,time);
        for(size_t i=0;i<=Input::Capacity;++i){press(26);release(26);}
        Check(!input.Poll(time)&&input.Held(time).empty(),"overflow cancels burst");
        size_t clips=0;
        Check(argc==2,"audio asset root required");
        for(auto const& file:std::filesystem::recursive_directory_iterator(argv[1])) {
            if(file.path().extension()!=".wav") continue;
            std::ifstream stream(file.path(),std::ios::binary);
            std::string bytes((std::istreambuf_iterator<char>(stream)),{});
            auto clip=audio::Decode(bytes); Check(clip&&!clip->Samples.empty(),"every original audio asset decodes"); ++clips;
            audio::Voice left; left.Sound=clip; left.Gain=1; left.Pan=-1; left.Loop=true;
            float samples[2048]{}; Check(audio::Mix(left,samples,1024),"loop remains active");
            bool signal=false;
            for(size_t i=0;i<1024;++i){Check(samples[2*i+1]==0,"hard-left cue cannot appear right"); signal=signal||samples[2*i]!=0;}
            Check(signal,"cue is audible signal");
            auto malformed=bytes; malformed[16]=char(0xff); malformed[17]=char(0xff); malformed[18]=char(0xff); malformed[19]=char(0x7f);
            Check(!audio::Decode(malformed),"oversized RIFF chunk rejected");
            left.Pitch=std::numeric_limits<float>::quiet_NaN(); Check(!audio::Mix(left,samples,1),"invalid pitch cannot poison mixer");
        }
        Check(clips>=30,"expected complete sound bank");
        Check(!audio::Decode("not a wave"),"malformed audio rejected");
        std::cout<<"Navigation chord ownership, lifetime, holds, pad movement route and "<<clips<<" WAV/mixer checks passed\n";
        return 0;
    } catch(std::exception const& error) {std::cerr<<error.what()<<'\n';return 1;}
}
