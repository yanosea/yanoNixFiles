#
# darwin (macOS) specific environment settings
#

if [[ "$OS" = "Darwin" ]]; then
  # karabiner and goku configuration
  : "${GOKU_EDN_CONFIG_FILE:=$XDG_CONFIG_HOME/karabiner/karabiner.edn}"
  export GOKU_EDN_CONFIG_FILE
  # development libraries and includes
  _sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk
  if [[ -d $_sdk/usr/include ]]; then
    : "${CPATH:=$_sdk/usr/include}"
    : "${C_INCLUDE_PATH:=$CPATH}"
    : "${CPLUS_INCLUDE_PATH:=$CPATH}"
    export CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
  fi
  if [[ -d $_sdk/usr/lib ]]; then
    : "${LIBRARY_PATH:=$_sdk/usr/lib}"
    export LIBRARY_PATH
  fi
  unset _sdk
  # keep cgo disabled unless the environment overrides it
  : "${CGO_ENABLED:=0}"
  export CGO_ENABLED
fi
