#include "NavigationInput.h"
#include "NavigationAudio.h"
#include "WorldAction.h"
#include <filesystem>
#include <fstream>
#include <iostream>
#include <limits>
#include <stdexcept>
using bg3se::navigation::Input;
namespace audio=bg3se::navigation::audio;
void Check(bool value,char const* message) { if(!value) throw std::runtime_error(message); }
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
