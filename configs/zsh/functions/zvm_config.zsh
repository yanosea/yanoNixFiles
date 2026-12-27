function zvm_config() {
  ZVM_NORMAL_MODE_CURSOR=$ZVM_CURSOR_BLINKING_BLOCK
  ZVM_INSERT_MODE_CURSOR=$ZVM_CURSOR_BLINKING_BLOCK
  ZVM_VISUAL_MODE_CURSOR=$ZVM_CURSOR_BLINKING_BLOCK
  ZVM_VISUAL_LINE_MODE_CURSOR=$ZVM_CURSOR_BLINKING_BLOCK
  ZVM_VISUAL_BLOCK_MODE_CURSOR=$ZVM_CURSOR_BLINKING_BLOCK
  ZVM_OPPEND_MODE_CURSOR=$ZVM_CURSOR_BLINKING_BLOCK
  ZVM_LINE_INIT_MODE=$ZVM_MODE_INSERT
}

# starship reads one palette per config; derive the mode configs from the base
function _starship_mode_configs() {
  local base=$XDG_CONFIG_HOME/starship/starship.toml
  local dir=$XDG_STATE_HOME/starship
  local line='palette = "everforest_normal"'
  [[ -r $base ]] || return 1
  local content
  content=$(<"$base")
  [[ $content == *$line* ]] || return 1
  command mkdir -p -- "$dir" || return 1
  local mode tmp
  for mode in insert replace visual; do
    tmp=$dir/$mode.tmp.$$
    print -r -- "${content/$line/palette = \"everforest_$mode\"}" >| "$tmp" || return 1
    command mv -f -- "$tmp" "$dir/$mode.toml" || return 1
  done
}

function zvm_after_init() {
  # the first prompt is insert mode
  if _starship_mode_configs; then
    export STARSHIP_CONFIG=$XDG_STATE_HOME/starship/insert.toml
  fi
  if command -v fzf >/dev/null 2>&1; then
    source <(fzf --zsh)
  fi
  # replace the ctrl-r widget that fzf --zsh just bound
  bindkey -M emacs '^R' _fzf_history_with_delete
  bindkey -M viins '^R' _fzf_history_with_delete
  # keep redo in normal mode
  bindkey -M vicmd '^R' zvm_vi_redo
  # fzf --zsh binds fzf-cd-widget to \ec; vi modes need Esc+c for normal mode
  bindkey -M viins -r '^[c'
  bindkey -M vicmd -r '^[c'
  # fzf --zsh rebinds ^I to its completion; hand it back to fzf-tab
  if (( $+widgets[fzf-tab-complete] )); then
    bindkey -M viins '^I' fzf-tab-complete
    bindkey -M emacs -r '^X.'
    zvm_bindkey viins '^X.' insert-last-word
  fi
  # arrow-key history search; vi normal mode keeps its own motion keys
  if (( $+widgets[history-substring-search-up] )); then
    bindkey -M emacs '^[[A' history-substring-search-up
    bindkey -M emacs '^[OA' history-substring-search-up
    bindkey -M emacs '^[[B' history-substring-search-down
    bindkey -M emacs '^[OB' history-substring-search-down
    bindkey -M viins '^[[A' history-substring-search-up
    bindkey -M viins '^[OA' history-substring-search-up
    bindkey -M viins '^[[B' history-substring-search-down
    bindkey -M viins '^[OB' history-substring-search-down
  fi
}

function zvm_after_select_vi_mode() {
  local dir=$XDG_STATE_HOME/starship
  local config=$XDG_CONFIG_HOME/starship/starship.toml
  case $ZVM_MODE in
    $ZVM_MODE_INSERT)
      [[ -r $dir/insert.toml ]] && config=$dir/insert.toml
      ;;
    $ZVM_MODE_VISUAL|$ZVM_MODE_VISUAL_LINE|$ZVM_MODE_VISUAL_BLOCK)
      [[ -r $dir/visual.toml ]] && config=$dir/visual.toml
      ;;
    $ZVM_MODE_REPLACE)
      [[ -r $dir/replace.toml ]] && config=$dir/replace.toml
      ;;
  esac
  if [[ $STARSHIP_CONFIG != $config ]]; then
    export STARSHIP_CONFIG=$config
  fi
}
