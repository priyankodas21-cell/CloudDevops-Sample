FROM alpine:3.22
RUN apk add --no-cache git git-daemon
# No receive-pack, so this server is read-only.
ENTRYPOINT ["git", "daemon", "--reuseaddr", "--export-all", "--base-path=/repos", "/repos"]
