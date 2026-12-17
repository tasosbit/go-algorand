# FNet algod image, built by scripts/fnet/docker-build.sh from the directory
# that scripts/fnet/build.sh stages. The layout (/node/algod etc.,
# ALGORAND_DATA=/node/data) is what fnet-algod-docker's docker-compose.yaml
# expects; keep it.
FROM alpine:3.23
ENV ALGORAND_DATA=/node/data
ENV PATH=$PATH:/node
RUN ["apk", "add", "--no-cache", "gcompat"]
COPY . /node
CMD ["/node/algod"]
