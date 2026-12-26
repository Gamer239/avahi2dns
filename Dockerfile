# syntax=docker/dockerfile:1
FROM alpine:3.25

# Empty = newest avahi2dns in Alpine's community repo (0.2.1-r1 at time of writing).
# Pass --build-arg AVAHI2DNS_VERSION=0.2.1-r1 to pin a build.
ARG AVAHI2DNS_VERSION=""

RUN apk add --no-cache avahi2dns${AVAHI2DNS_VERSION:+=$AVAHI2DNS_VERSION} \
 && command -v avahi2dns

EXPOSE 5354/udp 5354/tcp

ENTRYPOINT ["avahi2dns"]
CMD ["-a", "0.0.0.0", "-p", "5354", "-d", "local", "-t", "2s"]
