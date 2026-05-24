# Smart Photo Lab

Smart Photo Lab is a native macOS photo intelligence workspace. The first usable build focuses on scanning a selected folder for duplicate and visually similar photos, reviewing match groups, keeping the best candidate, and moving unneeded photos to Trash.

The longer-term direction is broader than duplicate cleanup: a smart lab for photo analysis, organization, repair, comparison, and automation.

## Current Features

- macOS SwiftUI app with sidebar-driven review workflow
- Folder scanning for exact and visually similar photos
- Hash and vision matching modes with adjustable similarity
- Suggested keep candidate per similarity group
- Safe review cards with reveal, keep, unkeep, and trash actions
- Reclaimable storage summary and similarity evidence metrics
- Custom macOS app icon

## Build

Open `Smart_Photo_Lab.xcodeproj` in Xcode, or run:

```bash
./script/build_and_run.sh
```

The build script writes derived data under `.build/DerivedData`.
