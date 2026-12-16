In multi-line code comments, break the line after each sentence instead of wrapping at a fixed width. Going a little past the usual width is fine if that lets the sentence end on the same line. A very long sentence may still wrap. This is a preference, not a hard rule.

Instead of:

```
# Since ESP-IDF v6.0 the MQTT client (esp-mqtt) is no longer bundled with
# ESP-IDF. It is a separate component in Espressif's registry, so the build has
# to download it. Without this, esp-idf-svc has no MQTT to link against.
```

write:

```
# Since ESP-IDF v6.0 the MQTT client (esp-mqtt) is no longer bundled with ESP-IDF.
# It is a separate component in Espressif's registry, so the build has to download it.
# Without this, esp-idf-svc has no MQTT to link against.
```
