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
