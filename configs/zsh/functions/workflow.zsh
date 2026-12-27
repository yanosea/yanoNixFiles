jj-sync-wait() {
  while true; do
    local output
    if ! output=$(jj sync 2>&1); then
      print -u2 -- "$output"
      return 1
    fi
    if [[ $output == *"Nothing changed"* ]]; then
      echo "[$(date '+%Y-%m-%d %H:%M:%S')] No changes yet..."
      sleep 5
    else
      echo "[$(date '+%Y-%m-%d %H:%M:%S')] Synced!"
      printf '%s\n' "$output"
      break
    fi
  done
}

gh-pr-merge-wait() {
  local pr_number="${1:-}"

  if [[ -z $pr_number ]]; then
    printf 'PR number: '
    read -r pr_number
    if [[ -z $pr_number ]]; then
      print -u2 -- "Error: PR number is required"
      return 1
    fi
  fi

  while true; do
    local info pr_state draft mergeable merge_state
    if ! info=$(gh pr view "$pr_number" --json state,isDraft,mergeable,mergeStateStatus \
        --jq '[.state, (.isDraft|tostring), (.mergeable // ""), (.mergeStateStatus // "")] | @tsv' 2>/dev/null); then
      print -u2 -- "Error: failed to read PR $pr_number"
      return 1
    fi
    IFS=$'\t' read -r pr_state draft mergeable merge_state <<<"$info"
    case $pr_state in
      MERGED)
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] Merged!"
        return 0
        ;;
      CLOSED)
        print -u2 -- "Error: PR $pr_number is closed"
        return 1
        ;;
    esac
    if [[ $draft == true ]]; then
      print -u2 -- "Error: PR $pr_number is a draft"
      return 1
    fi
    if [[ $merge_state == DIRTY || $merge_state == CONFLICTING || $mergeable == CONFLICTING ]]; then
      print -u2 -- "Error: PR $pr_number has conflicts"
      return 1
    fi
    # keep this usable from a script: without a strategy gh only asks interactively
    local merge_output
    if merge_output=$(gh pr merge "$pr_number" --merge 2>&1); then
      continue
    fi
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] merge attempt: $merge_output"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Not mergeable yet..."
    sleep 30
  done
}
