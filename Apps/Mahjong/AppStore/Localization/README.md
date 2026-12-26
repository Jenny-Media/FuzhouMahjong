# Mahjong · Play Together localization release

The in-app languages are Simplified Chinese, Traditional Chinese, English, and Spanish. The App Store drafts include English (U.S.), both Chinese scripts, and separate Spanish listings for Mexico and Spain. Both Spanish listings use the same in-app Spanish, with localized storefront copy. [App Store locale reference](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations)

For 1.7.0, update the description and What’s New in all five localizations. Use the [two-device review instructions](AppReview.en-US.txt) in App Review Information. Keep contact details in App Store Connect. Preserve the existing promotional text and purchase terms.

Keep live gameplay first. Replace the old nearby lobby with Home and update the language chooser. Preserve the Duo tabletop and outer-display views. Show the ruleset picker and the host’s recovery option in the remaining slots. The galleries use the iPhone with Dynamic Island (medium display), iPad 13-inch, and iPhone Duo slots. Use the supported resolution for each slot. [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)

Publish the localized support and privacy pages before using their URLs in App Store Connect or distributing a build that links to them. The pages contain a language picker and retain the existing Simplified Chinese URLs. Product copy for the trial and one-time unlock is in [InAppPurchases.md](InAppPurchases.md).

For the editorial pass, have a Fuzhou player check the gold-tile and scoring examples against the game. Have native readers check Traditional Chinese, English, and Spanish in the app, with Spanish readers from Mexico and Spain. Ask each reviewer to explain the dealer’s gold-tile exchange after reading the illustrated example.

For the device pass, choose a language at first launch, switch through the globe or Settings, and check that the saved hand resumes. Use VoiceOver during practice and scoring, and check the local-network and camera prompts in the iOS language. Have a Chinese host and Spanish guest join by QR, compare a finished hand’s scores, then disconnect and reclaim the same seat. Verify the trial, purchase, and restoration in the real StoreKit sandbox through TestFlight.
