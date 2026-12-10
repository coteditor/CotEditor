# Accessibility

CotEditor aims to be a plain text editor for everyone, including people who use assistive technologies. This document describes our approach to accessibility, the current state of support, and how to report accessibility issues.


## Our Approach

Respecting a diverse user base through accessibility is part of CotEditor’s [design philosophy](README.md#design-philosophy). Our goal is that every feature in CotEditor can be used with the accessibility features built into macOS, such as VoiceOver and keyboard navigation.

To achieve this, CotEditor builds on what macOS already provides instead of reinventing it:

- CotEditor uses standard AppKit and SwiftUI controls and the macOS text system wherever possible, so that assistive technologies work in CotEditor in the same way as in other Mac apps.
- We follow the accessibility guidance in Apple’s [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/accessibility). Because CotEditor is a native app, web standards such as WCAG don’t apply directly.
- When deciding how a feature should work with assistive technologies, we refer to Apple’s own apps, such as TextEdit, Pages, and Xcode.


## Current Support

### VoiceOver

- Controls have localized labels in all the languages that CotEditor supports.
- In the editor, press VO-Shift-H to hear the text counts shown in the status bar.
- In the editor, use the VoiceOver rotor to move between outline items or between the lines changed since the last Git commit.
- To reorder items in lists, such as snippets in settings and rules in Multiple Replace, press VO-Shift-M on an item and choose Move Up or Move Down from the context menu.
- VoiceOver announces the results of actions that don’t move the focus, such as finding and replacing text, finding text in a folder, and jumping to the next Git change.

### Keyboard

- You can assign keyboard shortcuts to menu commands and to text editing commands, such as moving the insertion point, in Shortcuts settings.
- You can move between and use controls with the keyboard when keyboard navigation or Full Keyboard Access is turned on in System Settings.

### Display

- Interface elements drawn by CotEditor itself, such as the line number view, follow the display settings in System Settings > Accessibility, such as Increase Contrast and Reduce Motion.
- You can change the colors of the editor with themes, and change the text size with Format > Font > Bigger or Smaller.


## Supported Environments

CotEditor works with the assistive technologies built into the [supported versions of macOS](README.md#supported-macos-versions). We mainly test with VoiceOver and keyboard navigation. Other assistive technologies, such as Voice Control and Switch Control, use the same accessibility information, but they aren’t tested regularly.


## Reporting Accessibility Issues

If any part of CotEditor is difficult or impossible to use with an assistive technology, please let us know. We consider such barriers to be bugs.

Create a new issue on our [Issues page](https://github.com/coteditor/CotEditor/issues) using the “Bug report” template. In addition to the usual information, please include:

- the assistive technology you use, such as VoiceOver, Full Keyboard Access, or Voice Control, and any related settings you changed
- what you expected to happen and what actually happened; with VoiceOver, what it actually read aloud
- how much the issue affects your work, for example, whether it prevents you from completing a task or whether there is a workaround

We add the “accessibility” label to these issues. To see whether your issue has already been reported, check the [list of accessibility issues](https://github.com/coteditor/CotEditor/issues?q=label%3Aaccessibility).

We welcome feedback in either English (preferred) or Japanese. If the cause of an issue turns out to be in macOS, we report it to Apple and, where possible, work around it in CotEditor.


## For Contributors

When you change the user interface, please keep the following in mind in addition to our [contributing guidelines](CONTRIBUTING.md):

- Don’t convey information by color alone, and make custom drawing follow display settings such as Increase Contrast and Reduce Motion.
- Make new operations available from the keyboard, for example, as menu commands.
- Use VoiceOver announcements only for results that users would otherwise miss.
- Check your changes with VoiceOver and with Accessibility Inspector in Xcode.
