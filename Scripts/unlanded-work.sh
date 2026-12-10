#!/bin/bash
#
# Lists every piece of Moves work that is not on main yet: uncommitted edits in any
# checkout, stashes, and branches or detached checkouts with commits main lacks, both
# here and on GitHub. Changes nothing. Exit status 1 when something was found.
#
# Run at the start of a session and before ending one (see "Branches and unlanded work"
# in AGENTS.md). An interrupted agent leaves its work uncommitted; this is how the next
# one finds it.
#
# Usage: ./Scripts/unlanded-work.sh
#
set -uo pipefail

cd "$(dirname "$0")/.." || exit 2
git fetch --quiet --prune origin 2>/dev/null || echo "note: could not reach GitHub; remote branches may be stale"

found=0
say() { found=1; echo "$@"; }

echo "== Checkouts with uncommitted work"
while read -r line; do
  case "$line" in
    "worktree "*) path="${line#worktree }" ;;
    "")
      if [[ -d "$path" ]]; then
        # import-staging is a gitignored folder some worktrees link to; it is not work.
        dirty="$(git -C "$path" status --porcelain --untracked-files=normal 2>/dev/null | grep -v ' import-staging$')"
        if [[ -n "$dirty" ]]; then
          say "  $path ($(echo "$dirty" | wc -l | tr -d ' ') files)"
          echo "$dirty" | head -n 15 | sed 's/^/      /'
        fi
      fi
      ;;
  esac
done < <(git worktree list --porcelain)

echo "== Checkouts whose commit main lacks"
while read -r line; do
  case "$line" in
    "worktree "*) path="${line#worktree }" ;;
    "HEAD "*) head="${line#HEAD }" ;;
    "")
      if [[ -n "${head:-}" ]] && ! git merge-base --is-ancestor "$head" main 2>/dev/null; then
        say "  $path at ${head:0:8}: $(git rev-list --count "main..$head") commits not on main"
      fi
      head=""
      ;;
  esac
done < <(git worktree list --porcelain)

echo "== Stashes"
while read -r entry; do
  [[ -n "$entry" ]] && say "  $entry"
done < <(git stash list --format='%gd  %cs  %gs')

echo "== Local branches with commits main lacks"
while read -r b; do
  n="$(git rev-list --count "main..$b")"
  [[ "$n" -gt 0 ]] && say "  $b: $n ($(git log -1 --format='%cd %s' --date=short "$b" | cut -c1-90))"
done < <(git for-each-ref refs/heads --format='%(refname:short)')

echo "== GitHub branches with commits main lacks"
while read -r b; do
  [[ "$b" == "origin" || "$b" == "origin/HEAD" ]] && continue
  n="$(git rev-list --count "main..$b")"
  [[ "$n" -gt 0 ]] && say "  $b: $n ($(git log -1 --format='%cd %s' --date=short "$b" | cut -c1-90))"
done < <(git for-each-ref refs/remotes/origin --format='%(refname:short)')

echo "== Branches already on main (delete them, and their worktree)"
while read -r b; do
  [[ "$b" == "main" ]] && continue
  [[ "$(git rev-list --count "main..$b")" -eq 0 ]] && say "  $b"
done < <(git for-each-ref refs/heads --format='%(refname:short)')
while read -r b; do
  [[ "$b" == "origin" || "$b" == "origin/HEAD" || "$b" == "origin/main" ]] && continue
  [[ "$(git rev-list --count "main..$b")" -eq 0 ]] && say "  $b"
done < <(git for-each-ref refs/remotes/origin --format='%(refname:short)')

if [[ "$(git rev-parse main)" != "$(git rev-parse origin/main 2>/dev/null)" ]]; then
  say "== main and origin/main differ: $(git rev-list --count origin/main..main) to push, $(git rev-list --count main..origin/main) to pull"
fi

if [[ $found -eq 0 ]]; then
  echo "Nothing unlanded: every checkout is clean and every branch is on main."
fi
exit $found
