# Dart architecture audit

PiliPlus uses [Lakos](https://pub.dev/packages/lakos), from the
[Awesome Dart](https://github.com/yissachar/awesome-dart) tooling list, to
inspect imports and exports between Dart libraries under `lib/`.

## Run locally

Install the pinned tool and generate a JSON report:

```bash
dart pub global activate lakos 2.0.7
mkdir -p build
lakos --format=json --metrics --node-metrics \
  --output=build/library-dependencies.json lib
```

The report includes library and dependency counts, dependency-cycle status,
and per-library metrics. It is also uploaded as the
`dart-library-dependency-report` artifact by the **Dart Architecture**
GitHub Actions workflow.

## Adoption policy

This is initially a report-only audit. Existing import cycles, if any, are
recorded rather than made build-blocking, so introducing the audit does not
break release builds unexpectedly. After the current dependency baseline has
been reviewed and cycles have been removed, CI can be tightened with
Lakos's `--no-cycles-allowed` option.

Lakos is a developer tool only; it does not add a runtime dependency to the
Android, iOS, desktop, or web application.
