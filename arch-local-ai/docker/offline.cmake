# Loaded through CMAKE_TOOLCHAIN_FILE in the offline Claude Code container.
# Projects that fetch googletest with FetchContent get the copy baked into the image
# instead of trying to download it (the container has no network).
set(FETCHCONTENT_SOURCE_DIR_GOOGLETEST "/opt/offline/src/googletest" CACHE PATH
    "googletest sources for offline FetchContent")
# Fail fast on any other download instead of hanging on DNS
set(FETCHCONTENT_UPDATES_DISCONNECTED ON CACHE BOOL "No update steps for fetched content")
