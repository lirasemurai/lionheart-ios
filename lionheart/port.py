"""Adapt pinned desktop sources for an offline, linked iOS app."""
import re
from pathlib import Path
host = Path('backends/host')
def rewrite(file, old, new):
    p=Path(file)
    s=p.read_text()
    assert s.count(old)==1, (file,old,s.count(old))
    p.write_text(s.replace(old,new))
def block(file, first, last, new=''):
    s=Path(file).read_text()
    start=s.index(first)
    rewrite(file,s[start:s.index(last,start)],new)

# Build Lionheart's linked host. No downloadable compilers, updater, network
# achievements, desktop toolchain, or external game modules on the phone.
cm=Path('CMakeLists.txt')
cm.write_text(cm.read_text().split('# Headless screenshot presenter/worker contract')[0])
block(cm,'find_package(PkgConfig REQUIRED)','add_library(ff8_options','''enable_language(OBJC)
add_subdirectory("../SDL" sdl2 EXCLUDE_FROM_ALL)
add_library(PkgConfig::SDL2 ALIAS SDL2-static)
''')
block(cm,'add_library(ff8_mod_import STATIC','target_link_libraries(ff8_screenshot')
block(cm,'  target_link_options(ff8 PRIVATE -Wl,--wrap=cdrom_dma','  option(FF8_VULKAN_TESTING')
block(cm,'  foreach(symbol triangle rectangle line fill copy store store_span)','endif()')
rewrite(cm,'  include(tools/assetgen/host.cmake)','''  set(ASSETGEN_COMMAND "${CMAKE_SOURCE_DIR}/native-assets/assetgen")''')
cm.write_text(cm.read_text()+Path('mobile/ios.cmake').read_text())
main=host/'main.c'
block(main,'static int toolchain_progress','static void print_usage')
block(main,'    if(argc>1 && !strcmp(argv[1],"--toolchain-install"))','    cpu_t *c;')
block(main,'    atexit(host_mod_import_shutdown);','    active_options = &options;')
rewrite(main,'int main(int argc, char **argv) {','int lionheart_run(int argc, char **argv) {')
# Load the matching EXE from the user's disc using Lionheart's retail reader.
rewrite(main,'#ifdef FF8_PLAYER\nstatic int load_exe', '#include "disc_identity.h"\n#if 1\nstatic int load_exe')
rewrite(main,'if (!load_exe(c, exe_path))','if (!disc_count || !load_exe(c, NULL))')
display=host/'display.c'
rewrite(display,'#include <SDL.h>', '''#include <SDL.h>
#include <SDL_syswm.h>
#include <unistd.h>
#include "audio.h"
#include "../../mobile/mobile_pad.h"''')
rewrite(display,'    return pressed;', '''    return port ? pressed : (uint16_t)~mobile_buttons();''')
rewrite(display,'    if (SDL_InitSubSystem(SDL_INIT_GAMECONTROLLER)) { fail(SDL_GetError()); return 0; }',
        '    /* Native GameController.framework owns pad routing. */')
rewrite(display,'    if (host.video) plain_events();','''    if (host.video) {
        plain_events();
        SDL_SysWMinfo info;
        SDL_VERSION(&info.version);
        if (!host.window || !SDL_GetWindowWMInfo(host.window,&info)) return;
        static unsigned frames;
        if (++frames==180) unlink(".gpu-starting");
        int paused=0;
        while (!host.quit) {
            int cmd=mobile_tick(info.info.uikit.window,host.inserted,host.discs);
            if (!cmd) break;
            if (!paused) { host_audio_pause(); paused=1; }
            if (cmd==2 || cmd==3) {
                host.state_action=cmd==2 ? 1 : 2;
                mobile_result(1);
            } else if (cmd>10) {
                host.disc_request=cmd-10;
                mobile_result(1);
            }
            SDL_Delay(12);
            plain_events();
        }
        if (paused) host_audio_resume();
    }''')
# Darwin's linker lacks GNU --wrap. Give each original implementation a
# private name in its defining file; callers enter the normal host observer.
for path,names,wrapper in [
    ('runtime/gpu_raster_soft.c',['gpu_raster_'+n for n in 'triangle rectangle line fill copy store store_span'.split()],'vulkan_renderer.cpp'),
    ('runtime/cdrom.c',['cdrom_dma'],'movie_observer.c'),
    ('runtime/mdec.c',['mdec_write'],'movie_observer.c')]:
    p=Path(path)
    p.write_text(''.join(f'#define {n} __real_{n}\n' for n in names)+p.read_text())
    for name in names:
        rewrite(host/wrapper,'__wrap_'+name+'(',name+'(')

# Keep the static MoltenVK exports separate from volk's function pointers.
v=Path('third_party/parallel-psx')
h=v/'volk/volk.h'
symbols=re.findall(r'^extern PFN_\w+ (vk\w+);',h.read_text(),re.M)
assert 'vkGetInstanceProcAddr' in symbols
rewrite(h,'#define VOLK_H_', '#define VOLK_H_\n'+''.join(f'#define {n} lh_{n}\n' for n in symbols))
sd=Path('../SDL/src/video/uikit/SDL_uikitvulkan.m')
rewrite(sd,'#include <dlfcn.h>', '''#include <dlfcn.h>
extern PFN_vkVoidFunction lionheart_vk_proc(VkInstance,const char*) __asm("_vkGetInstanceProcAddr");''')
block(sd,'        vkGetInstanceProcAddr =\n        (PFN_vkGetInstanceProcAddr)dlsym(DEFAULT_HANDLE,','    }','        vkGetInstanceProcAddr = lionheart_vk_proc;\n')
rewrite(host/'vulkan_renderer.cpp','Context::init_loader(nullptr)',
        'Context::init_loader(reinterpret_cast<PFN_vkGetInstanceProcAddr>(SDL_Vulkan_GetVkGetInstanceProcAddr()))')
rewrite(v/'vulkan/vulkan.cpp','std::vector<const char *> enabled_extensions;', '''std::vector<const char *> enabled_extensions;
    if (has_vk_extension(queried_extensions,"VK_KHR_portability_subset"))
        enabled_extensions.push_back("VK_KHR_portability_subset");''')

# Darwin exposes nanosecond file timestamps through the *timespec fields.
state = host/'state_disc.c'
rewrite(state, '#define _POSIX_C_SOURCE 200809L', '#define _DARWIN_C_SOURCE 1')
state.write_text(state.read_text().replace('st_mtim.', 'st_mtimespec.').replace('st_ctim.', 'st_ctimespec.'))

# Count submitted frames, including interpolated Vulkan presents. UI and
# guest VBlanks run on the main thread, the Vulkan presenter can be a worker.
rewrite(host/'vulkan_renderer.cpp', '#include "vulkan_renderer.h"',
        '#include "vulkan_renderer.h"\nextern "C" void mobile_presented(void);')
queue = 'b.wsi->present(b.present_index,b.wsi_frame(),wall_milliseconds(),target);'
rewrite(host/'vulkan_renderer.cpp',queue,queue+'\n    mobile_presented();')
sw = '        SDL_RenderPresent(host.renderer);\n    }\n    if (capture) ++host.frame;'
rewrite(display,sw,sw.replace('SDL_RenderPresent(host.renderer);','SDL_RenderPresent(host.renderer);\n        mobile_presented();'))

# Use the game's DualShock protocol only when explicitly selected at launch.
rewrite(host/'input.c','#include "input.h"','#include "input.h"\n#include "../../mobile/mobile_pad.h"')
rewrite(host/'input.c','input->dualshock && host_input_controller(port)', '(port ? input->dualshock && host_input_controller(port) : mobile_analog())')
rewrite(host/'input.c','host_input_axes(port, axes);','if (port) host_input_axes(port, axes); else mobile_axes(axes);')
rewrite(host/'input.c','host_input_feedback(port, sio_pad_output(c, port), analog && input->rumble);','''if (!port && analog) {
            sio_pad_output_t out = sio_pad_output(c, port);
            mobile_rumble(out.small_motor,out.large_motor);
        }''')
rewrite(main,'#include "boosters.h"', '#include "boosters.h"\n#include "../../mobile/mobile_pad.h"')
rewrite(main,'    host_input_sync(c, &input);','''    static int mobile_rate=1;
    if (mobile_rate!=mobile_speed()) {
        mobile_rate=mobile_speed();
        host_boosters_set_speed(&boosters,mobile_rate>1);
        host_audio_speed(mobile_rate);
    }
    if (mobile_no_encounters()!=boosters.no_encounters) {
        host_boosters_set_gameplay(&boosters,mobile_no_encounters(),0);
        if (mobile_no_encounters()) { host_ra_lockout(); host_states_taint(); }
    }
    host_input_sync(c, &input);''')
# The same insert-disc overlay runs on loading later saves and story transitions.
rewrite(host/'boosters.h','void host_boosters_init(', 'int mobile_intro_loaded(const cpu_t *c);\nvoid host_boosters_init(')
rewrite(host/'boosters.c','static int game_live(', 'int mobile_intro_loaded(const cpu_t *c) { return boot_module(c); }\nstatic int game_live(')
rewrite(main,'        if (!disc) disc = live;', '''        if (!disc) disc = live;
        static unsigned wait_ticks, previous_expected;
        static uint64_t polls;
        unsigned expected=c->ram[0x77378u+0xe2cu];
        hw_cd_t *drive=&c->hw->cd;
        if (expected!=previous_expected || disc || !mobile_auto_disc()) wait_ticks=0;
        previous_expected=expected;
        if (!disc && mobile_auto_disc() && drive->commands[1]!=polls) {
            unsigned prompt=drive->command==1 && !drive->shell_open && !drive->reading &&
                c->ram[0x7737a]==0xff && c->ram[0x7737b]==8 && mobile_intro_loaded(c);
            unsigned target=mobile_disc_request(prompt,expected,mobile_inserted_disc(),disc_count,&wait_ticks);
            if (target && disc_paths[target-1]) {
                unsigned actual=0;
                if (host_disc_identify(disc_paths[target-1],0,&actual,error,sizeof error) && actual==target)
                    disc=target;
                else fprintf(stderr,"Auto disc: could not validate disc %u\\n",target);
            }
        }
        polls=drive->commands[1];''')
rewrite(main,'#include "boosters.h"', '#include "boosters.h"\n#include "disc_id.h"')

# Preview metadata is written only after the engine commits a state.
states=host/'states.c'
rewrite(states,'#include "states.h"', '''#include "states.h"
extern void mobile_saved(const char *, unsigned, unsigned, unsigned, unsigned);
extern int mobile_resume_slot(void);''')
rewrite(states,'        host_osd_event(HOST_OSD_SAVED,states.requested_slot,NULL);','''        unsigned secs=0;
        for (unsigned k=0;k<4;k++) secs|=(unsigned)c->ram[0x77378+0xcd0+k]<<(8*k);
        mobile_saved(path,states.requested_slot,states.disc,secs,c->ram[0x5f158]);
        host_osd_event(HOST_OSD_SAVED,states.requested_slot,NULL);''')
rewrite(states,'    unsigned action = host_input_state();','''    unsigned action = host_input_state();
    static int checked;
    if (!checked) {
        checked=1;
        int slot=mobile_resume_slot();
        if (!action && slot>=0 && slot<10 && host_states_slot_available(slot,NULL,0)) {
            states.slot=(unsigned)slot;
            host_display_state_slot(states.slot);
            action=2;
        }
    }''')

# The existing accessor lives inside FF8_GUI, which is disabled on iOS.
rewrite(display, 'void host_display_disc(unsigned inserted)', '''unsigned mobile_inserted_disc(void) { return host.inserted ? host.inserted : 1; }
void host_display_disc(unsigned inserted)''')
