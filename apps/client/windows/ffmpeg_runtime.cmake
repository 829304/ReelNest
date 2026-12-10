# Shared LGPL FFmpeg for optional local music tag writing.
set(reelnest_ffmpeg_tag "autobuild-2026-11-27-12-42")
set(reelnest_ffmpeg_name "ffmpeg-n8.1.3-41-ga8029b6528-win64-lgpl-shared-8.1")
set(reelnest_ffmpeg_sha256 "bb63313643f91add6ab97f546c216b07378476f4953f983c9e1c8875f4ff9558")
set(reelnest_ffmpeg_dir "${CMAKE_BINARY_DIR}/reelnest_ffmpeg/${reelnest_ffmpeg_tag}")
set(reelnest_ffmpeg_archive "${reelnest_ffmpeg_dir}/${reelnest_ffmpeg_name}.zip")
file(MAKE_DIRECTORY "${reelnest_ffmpeg_dir}")

set(reelnest_ffmpeg_archive_valid FALSE)
if(EXISTS "${reelnest_ffmpeg_archive}")
  file(SHA256 "${reelnest_ffmpeg_archive}" reelnest_ffmpeg_actual)
  if(reelnest_ffmpeg_actual STREQUAL reelnest_ffmpeg_sha256)
    set(reelnest_ffmpeg_archive_valid TRUE)
  endif()
endif()
if(NOT reelnest_ffmpeg_archive_valid)
  message(STATUS "Downloading pinned LGPL FFmpeg ${reelnest_ffmpeg_tag}")
  foreach(reelnest_ffmpeg_attempt RANGE 1 3)
    file(DOWNLOAD
      "https://github.com/FFmpeg-Builds/FFmpeg-Builds/releases/download/${reelnest_ffmpeg_tag}/${reelnest_ffmpeg_name}.zip"
      "${reelnest_ffmpeg_archive}"
      TLS_VERIFY ON TIMEOUT 300 INACTIVITY_TIMEOUT 45
      STATUS reelnest_ffmpeg_download
    )
    list(GET reelnest_ffmpeg_download 0 reelnest_ffmpeg_download_status)
    if(reelnest_ffmpeg_download_status EQUAL 0)
      file(SHA256 "${reelnest_ffmpeg_archive}" reelnest_ffmpeg_actual)
      if(reelnest_ffmpeg_actual STREQUAL reelnest_ffmpeg_sha256)
        set(reelnest_ffmpeg_archive_valid TRUE)
        break()
      endif()
    endif()
  endforeach()
  if(NOT reelnest_ffmpeg_archive_valid)
    message(FATAL_ERROR "Pinned LGPL FFmpeg download/hash verification failed: ${reelnest_ffmpeg_download}")
  endif()
endif()

set(reelnest_ffmpeg_files
  bin/ffmpeg.exe
  bin/avcodec-62.dll
  bin/avdevice-62.dll
  bin/avfilter-11.dll
  bin/avformat-62.dll
  bin/avutil-60.dll
  bin/swresample-6.dll
  bin/swscale-9.dll
)
set(reelnest_ffmpeg_unpack "")
foreach(reelnest_ffmpeg_file IN LISTS reelnest_ffmpeg_files)
  list(APPEND reelnest_ffmpeg_unpack "${reelnest_ffmpeg_name}/${reelnest_ffmpeg_file}")
  list(APPEND reelnest_ffmpeg_runtime "${reelnest_ffmpeg_dir}/${reelnest_ffmpeg_name}/${reelnest_ffmpeg_file}")
endforeach()
set(reelnest_ffmpeg_license "${reelnest_ffmpeg_dir}/${reelnest_ffmpeg_name}/LICENSE.txt")
execute_process(
  COMMAND "${CMAKE_COMMAND}" -E tar xf "${reelnest_ffmpeg_archive}"
    ${reelnest_ffmpeg_unpack} "${reelnest_ffmpeg_name}/LICENSE.txt"
  WORKING_DIRECTORY "${reelnest_ffmpeg_dir}"
  RESULT_VARIABLE reelnest_ffmpeg_extract_status
)
if(NOT reelnest_ffmpeg_extract_status EQUAL 0)
  message(FATAL_ERROR "Pinned LGPL FFmpeg extraction failed")
endif()
