# Test-only image of tests/env-config.sh: /app/data belongs to uid 1234 and the
# image runs as that uid. A new named volume mounted at /app/data takes the
# owner of this directory from the image when it is first mounted, so a test
# prepares a volume of that owner without a root container. Docker copies the
# owner of an image directory again at every mount while the volume is empty,
# so the directory holds a file of that owner and the volume stays non-empty.
FROM mwaeckerlin/very-base
RUN mkdir -p /app/data && touch /app/data/.owner && chown -R 1234:1234 /app/data
USER 1234
