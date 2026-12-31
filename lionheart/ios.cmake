
target_include_directories(parallel_psx SYSTEM PUBLIC "${MVK}/include")
target_sources(ff8 PRIVATE mobile/entry.m mobile/mobile.m)
set_source_files_properties(mobile/entry.m mobile/mobile.m PROPERTIES COMPILE_OPTIONS "-fobjc-arc")
target_link_libraries(ff8 PRIVATE SDL2main SDL2-static
    "${MVK}/static/MoltenVK.xcframework/ios-arm64/libMoltenVK.a"
    "-framework CoreHaptics" "-framework UIKit" "-framework Foundation" "-framework Metal" "-framework QuartzCore"
    "-framework GameController" "-framework IOSurface" "-framework CoreGraphics"
    "-framework CoreVideo" "-framework MetalKit")
set_target_properties(ff8 PROPERTIES OUTPUT_NAME Lionheart MACOSX_BUNDLE TRUE
    MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/mobile/Info.plist.in")
target_link_options(ff8 PRIVATE -Wl,-stack_size,0x1000000)
