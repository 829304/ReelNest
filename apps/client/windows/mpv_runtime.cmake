# media-kit's 2023 Windows binary omits the FFmpeg mirror filters. Keep its
# import library/headers and ANGLE, but ship one pinned LGPL libmpv DLL for both
# the Dart API and the C++ texture plugin (never load a second copy by path).
if(NOT FLUTTER_TARGET_PLATFORM STREQUAL "windows-x64")
  message(FATAL_ERROR "The pinned libmpv runtime currently supports Windows x64 only")
endif()

set(reelnest_mpv_tag "2026-12-20-ec87451370")
set(reelnest_mpv_name "mpv-dev-lgpl-x86_64-20261220-git-ec87451370.7z")
set(reelnest_mpv_sha256 "6b21e1873a82c0957cb10b94226cf5854122330ade171d3bffc82da6ec5688f8")
set(reelnest_mpv_dll_sha256 "b9c299a91747ca29cfb154928ccf8a5df1a87af78a54564d4553d053ba7ebba1c")
set(reelnest_mpv_dir "${CMAKE_BINARY_DIR}/reelnest_mpv/${reelnest_mpv_tag}")
set(reelnest_mpv_archive "${reelnest_mpv_dir}/${reelnest_mpv_name}")
set(reelnest_mpv_dll "${reelnest_mpv_dir}/libmpv-2.dll")
file(MAKE_DIRECTORY "${reelnest_mpv_dir}")

set(reelnest_mpv_valid FALSE)
if(EXISTS "${reelnest_mpv_dll}")
  file(SHA256 "${reelnest_mpv_dll}" reelnest_mpv_actual)
  if(reelnest_mpv_actual STREQUAL reelnest_mpv_dll_sha256)
    set(reelnest_mpv_valid TRUE)
  endif()
endif()
if(NOT reelnest_mpv_valid)
  set(reelnest_mpv_archive_valid FALSE)
  if(EXISTS "${reelnest_mpv_archive}")
    file(SHA256 "${reelnest_mpv_archive}" reelnest_mpv_actual)
    if(reelnest_mpv_actual STREQUAL reelnest_mpv_sha256)
      set(reelnest_mpv_archive_valid TRUE)
    endif()
  endif()
  if(NOT reelnest_mpv_archive_valid)
    message(STATUS "Downloading pinned LGPL libmpv ${reelnest_mpv_tag}")
    foreach(reelnest_mpv_attempt RANGE 1 3)
      file(DOWNLOAD
        "https://github.com/zhongfly/mpv-winbuild/releases/download/${reelnest_mpv_tag}/${reelnest_mpv_name}"
        "${reelnest_mpv_archive}"
        TLS_VERIFY ON TIMEOUT 180 INACTIVITY_TIMEOUT 30
        STATUS reelnest_mpv_download
      )
      list(GET reelnest_mpv_download 0 reelnest_mpv_download_status)
      if(reelnest_mpv_download_status EQUAL 0)
        file(SHA256 "${reelnest_mpv_archive}" reelnest_mpv_actual)
        if(reelnest_mpv_actual STREQUAL reelnest_mpv_sha256)
          set(reelnest_mpv_archive_valid TRUE)
          break()
        endif()
      endif()
    endforeach()
    if(NOT reelnest_mpv_archive_valid)
      message(FATAL_ERROR "Pinned LGPL libmpv download/hash verification failed: ${reelnest_mpv_download}")
    endif()
  endif()
  find_program(reelnest_7z NAMES 7z 7z.exe)
  if(reelnest_7z)
    file(REMOVE_RECURSE "${reelnest_mpv_dir}/include")
    file(REMOVE "${reelnest_mpv_dir}/libmpv.dll.a" "${reelnest_mpv_dll}")
    execute_process(
      COMMAND "${reelnest_7z}" e -y -aoa "${reelnest_mpv_archive}"
        "libmpv-2.dll"
        "-o${reelnest_mpv_dir}"
      RESULT_VARIABLE reelnest_mpv_extract_status
    )
  else()
    execute_process(
      COMMAND "${CMAKE_COMMAND}" -E tar xf "${reelnest_mpv_archive}"
      WORKING_DIRECTORY "${reelnest_mpv_dir}"
      RESULT_VARIABLE reelnest_mpv_extract_status
    )
  endif()
  if(NOT reelnest_mpv_extract_status EQUAL 0)
    message(FATAL_ERROR "Pinned LGPL libmpv extraction failed")
  endif()
  if(NOT EXISTS "${reelnest_mpv_dll}")
    message(FATAL_ERROR "Pinned LGPL libmpv extraction did not produce libmpv-2.dll")
  endif()
  file(SHA256 "${reelnest_mpv_dll}" reelnest_mpv_actual)
  if(NOT reelnest_mpv_actual STREQUAL reelnest_mpv_dll_sha256)
    file(SIZE "${reelnest_mpv_dll}" reelnest_mpv_size)
    message(FATAL_ERROR "Pinned LGPL libmpv DLL hash does not match (actual=${reelnest_mpv_actual}, size=${reelnest_mpv_size})")
  endif()
endif()

set(reelnest_mpv_replaced FALSE)
foreach(library IN LISTS PLUGIN_BUNDLED_LIBRARIES)
  get_filename_component(library_name "${library}" NAME)
  if(library_name STREQUAL "libmpv-2.dll")
    list(REMOVE_ITEM PLUGIN_BUNDLED_LIBRARIES "${library}")
    set(reelnest_mpv_replaced TRUE)
  endif()
endforeach()
if(NOT reelnest_mpv_replaced)
  message(FATAL_ERROR "media-kit libmpv bundle changed; review the runtime replacement")
endif()
list(APPEND PLUGIN_BUNDLED_LIBRARIES "${reelnest_mpv_dll}")
