# The official OpnForm client image (Node 24, Nuxt), pinned to the same release as the API
# image in ../Dockerfile: bump both together.
FROM jhumanj/opnform-client:2.9.0

COPY --chmod=0755 client/railway-client /usr/local/bin/

USER node
CMD ["railway-client"]
