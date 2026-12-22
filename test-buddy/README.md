# Test Buddy

<img src="Resources/AppIcon.png" alt="Test Buddy icon: two taps with overlapping ripples" width="128">

A small companion for [Test App](../test-app/). It tests how two apps work
together:

- **Messages:** Test App opens it with a link, and it can reply
- **Shared data:** both apps change the same number and notes
- **Share sheet:** send text, links or pictures to it from any app
- **Clipboard:** copy in one app and paste in the other

Set up xtool as described in [Test App's README](../test-app/README.md#build-it),
then run this here with your iPhone connected:

```bash
xtool dev run
```

Sign both apps with the same Apple Account, or they can't share data.

## License

Free to use, with credit to TheCrashWizrd8 for commercial use. See the
[license](../LICENSE).
