# Contributing

## Before you open a pull request

Format the code and run the tests:

```bash
swift format -i -r Packages PluggedIn PluggedInMac PluggedInTests PluggedInUITests
```

```bash
xcodebuild test -scheme PluggedIn -destination 'platform=iOS Simulator,name=iPhone 17'
```

`PluggedInCore` also runs on a Mac, which is faster while you work on it. Some of its tests, such as those that pass arguments to real shells, run only there:

```bash
swift test --package-path Packages/PluggedInCore
```

The Mac app has tests of its own, which run only on a Mac:

```bash
swift test --package-path Packages/CompanionFeature
```

## Where code goes

- Keep a change inside one package where you can. Packages depend on `PluggedInCore` and `DesignSystem`, never on each other.
- An interface in `PluggedInCore` affects every package. Change it in its own pull request, together with its fake.
- New files need no change to the Xcode project.
- Read the [security rules](docs/architecture.md#security-rules) before you touch connections, credentials or commands.

## Style

- Write a comment only for what the code can't say, such as why something surprising is needed.
- Start a commit message with a verb and say what changes: "Refuse a changed host key".
- In the pull request, explain why the change is needed and how you tested it.
