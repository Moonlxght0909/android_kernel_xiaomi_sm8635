
#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================
# GOOGLE ANDROID COMMON KERNEL AUTO UPSTREAM
# ==========================================

UPSTREAM_REPO="https://android.googlesource.com/kernel/common"
UPSTREAM_BRANCH="android14-6.1-lts"

TARGET_REMOTE="origin"
TARGET_BRANCH="main"

UPSTREAM_REF="refs/remotes/upstream/${UPSTREAM_BRANCH}"

log() {
    echo "[$(date -u '+%Y-%m-%d %H:%M:%S UTC')] $*"
}

fail() {
    log "ERROR: $*"
    exit 1
}

cleanup() {
    if git rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1; then
        log "Aborting incomplete merge..."
        git merge --abort || true
    fi
}

trap cleanup ERR

# ==========================================
# CHECK ENVIRONMENT
# ==========================================

git rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    || fail "Not inside Git repository"

git config user.name "github-actions[bot]"
git config user.email \
    "41898282+github-actions[bot]@users.noreply.github.com"

git fetch "$TARGET_REMOTE" "$TARGET_BRANCH"

git switch -C "$TARGET_BRANCH" \
    "refs/remotes/${TARGET_REMOTE}/${TARGET_BRANCH}"

log "Target branch: $TARGET_BRANCH"

# ==========================================
# CONFIGURE UPSTREAM
# ==========================================

if git remote get-url upstream >/dev/null 2>&1; then
    git remote set-url upstream "$UPSTREAM_REPO"
else
    git remote add upstream "$UPSTREAM_REPO"
fi

log "Upstream: $UPSTREAM_REPO"
log "Upstream branch: $UPSTREAM_BRANCH"

# ==========================================
# FETCH GOOGLE COMMON KERNEL
# ==========================================

log "Fetching Google ACK 6.1..."

git fetch --no-tags upstream \
    "+refs/heads/${UPSTREAM_BRANCH}:${UPSTREAM_REF}" \
    || fail "Failed to fetch Google upstream"

UPSTREAM_HASH=$(git rev-parse "$UPSTREAM_REF")

log "Google upstream commit: $UPSTREAM_HASH"

# ==========================================
# CHECK ANCESTRY
# ==========================================

if ! git merge-base HEAD "$UPSTREAM_REF" >/dev/null 2>&1; then
    fail "No common ancestor. Automatic merge is unsafe."
fi

# ==========================================
# MERGE UPSTREAM
# ==========================================

log "Merging Google ACK into $TARGET_BRANCH..."

if git merge --no-ff --no-edit -X ours "$UPSTREAM_REF"; then

    log "Merge completed without unresolved conflicts."

else

    if ! git rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1; then
        fail "Merge failed for a reason other than resolvable conflicts."
    fi

    log "Conflicts detected."
    log "Applying conflict policy: KEEP MAIN VERSION (OURS)."

    mapfile -d '' -t CONFLICTS < <(
        git diff --name-only --diff-filter=U -z
    )

    if [[ ${#CONFLICTS[@]} -eq 0 ]]; then
        fail "Merge failed but no conflict paths were found."
    fi

    for FILE in "${CONFLICTS[@]}"; do

        log "Resolving: $FILE"

        # Keep the version from main.
        # If main deleted the file, retain that deletion.
        if ! git checkout --ours -- "$FILE"; then
            git rm -f --ignore-unmatch -- "$FILE" || true
        fi

    done

    # Stage resolved changes.
    git add -A

    # Ensure there are no remaining conflicts.
    if [[ -n "$(git diff --name-only --diff-filter=U)" ]]; then
        fail "Some conflicts remain unresolved."
    fi

    log "All conflicts resolved using main versions."

    git commit -m \
        "Merge Google Android Common Kernel 6.1 upstream"
fi

# ==========================================
# VERIFY MERGE
# ==========================================

if ! git merge-base --is-ancestor "$UPSTREAM_REF" HEAD; then
    fail "Upstream commit is not an ancestor of the result."
fi

log "Merge verification successful."

# ==========================================
# PUSH TO GITHUB MAIN
# ==========================================

log "Pushing updates to GitHub..."

git push "$TARGET_REMOTE" \
    "HEAD:refs/heads/${TARGET_BRANCH}" \
    || fail "Push failed"

# ==========================================
# FINAL VERIFICATION
# ==========================================

log "=========================================="
log "GOOGLE ACK UPSTREAM SUCCESS"
log "=========================================="
log "Repository branch: $TARGET_BRANCH"
log "Upstream branch: $UPSTREAM_BRANCH"
log "Upstream commit: $UPSTREAM_HASH"
log "Current commit: $(git rev-parse HEAD)"
log "=========================================="

trap - ERR
