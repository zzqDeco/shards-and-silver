FROM scratch
COPY shards-relay /shards-relay
COPY shards-referee /shards-referee
COPY notices/ /notices/
USER 65532:65532
ENTRYPOINT ["/shards-relay", "-listen", ":17861"]
