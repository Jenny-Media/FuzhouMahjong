# Mahjong Rules library

Each non-Fuzhou profile names one rule edition. Use the rule maker, tournament organizer, or game operator as the source when it publishes the rules. Label community summaries and publisher pages that point to a separately sold rulebook or card. Write the explanations and examples in our own words.

Add a profile to the appropriate file under `profiles/` with a stable slug and all four locales. Keep the same rule decision and example facts in each translation. The `table` text explains the choice players may need to confirm at their own table. Only the Fuzhou guide describes the app's current rules.

A profile can include a `[slug.walkthrough]` table with a list of `{ title, text }` steps for each locale. Keep the steps in the same order and use the named edition’s scoring table for both discard and self-draw.

Run `python3 website/.rules-source/build.py` from the repository root to generate the guides, localized directory cards, and sitemap entries. Run the same command with `--check` to detect stale output. Python 3.11 or later is required for authoring. The site still serves static HTML. Keep locale directory names and the Fuzhou slug reserved. If you retire or rename a slug, remove its generated pages after choosing how to handle existing links. Both generation and check mode report retired pages left under `website/rules/`.
