# Contributing

Issues and pull requests are welcome.

Problems in Yggdrasil itself (routing, protocol, crashes not caused by the container)
belong to [Yggdrasil](https://github.com/yggdrasil-network/yggdrasil-go). Open an issue here when the problem is in
the image, the entrypoint, the build or the RouterOS setup described in the README.

## Reporting a problem

Use the issue templates. Include the RouterOS version and board, the
architecture, the image tag and the relevant part of the container log
(`/log/print where topics~"container"`). Remove keys, passwords and public
addresses you do not want to publish.

## Pull requests

- One change per pull request, with a short description of why.
- Keep the image small: no extra packages without a reason.
- Shell scripts must stay POSIX `sh` (busybox `ash`) and pass `sh -n`.
- Update all four README files (`README.md`, `README.ru.md`, `README.uk.md`,
  `README.pl.md`) when behaviour or settings change.

## Local check

```
docker buildx build --platform linux/arm64 --build-arg YGGDRASIL_VERSION=0.5.15 -t ygg-test --load .
```

CI builds and smoke-tests every pull request.
