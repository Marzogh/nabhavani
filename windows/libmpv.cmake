# media_kit loads this DLL from beside the executable. Use the upstream build
# that publishes its matching source and licence texts with each release.
set(LIBMPV_RELEASE "20261021-1")
set(LIBMPV_ARCHIVE "mpv-dev-x86_64-20261021-git-0b7ed67.7z")
set(LIBMPV_DIR "${CMAKE_CURRENT_BINARY_DIR}/libmpv-${LIBMPV_RELEASE}")
set(LIBMPV_SHA256 "b3d1a4b3a8e202c28369a46f5fb776baa0742e38de8c9d0757b0255bcb8223d1")
file(MAKE_DIRECTORY "${LIBMPV_DIR}")

file(DOWNLOAD
  "https://github.com/freeKC/libmpv-builds/releases/download/${LIBMPV_RELEASE}/${LIBMPV_ARCHIVE}"
  "${LIBMPV_DIR}/${LIBMPV_ARCHIVE}"
  EXPECTED_HASH "SHA256=${LIBMPV_SHA256}"
  TLS_VERIFY ON
  TIMEOUT 180
  INACTIVITY_TIMEOUT 30
)

if(NOT EXISTS "${LIBMPV_DIR}/libmpv-2.dll" OR NOT IS_DIRECTORY "${LIBMPV_DIR}/licenses")
  message(STATUS "Extracting the verified Windows libmpv archive")
  execute_process(
    COMMAND "${CMAKE_COMMAND}" -E tar xf "${LIBMPV_ARCHIVE}"
    WORKING_DIRECTORY "${LIBMPV_DIR}"
    RESULT_VARIABLE LIBMPV_EXTRACT_RESULT
  )
  if(NOT LIBMPV_EXTRACT_RESULT EQUAL 0
      OR NOT EXISTS "${LIBMPV_DIR}/libmpv-2.dll"
      OR NOT IS_DIRECTORY "${LIBMPV_DIR}/licenses")
    message(FATAL_ERROR "The Windows libmpv archive did not supply the DLL and licence texts.")
  endif()
endif()

install(FILES "${LIBMPV_DIR}/libmpv-2.dll" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)
install(FILES "${LIBMPV_DIR}/BUILDINFO.txt" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}/libmpv-licenses"
  COMPONENT Runtime)
install(DIRECTORY "${LIBMPV_DIR}/licenses/" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}/libmpv-licenses"
  COMPONENT Runtime)
install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/../LICENSE" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)
