# ScriptureCast

A lightweight, open-source alternative to ProPresenter designed specifically for displaying scriptures and song lyrics in church services.

## Features

- **Dual Screen Support**: Operator console on your main screen, full-screen presentation on the projector/secondary screen.
- **Bible API Integration**: Fetch verses instantly from multiple translations (KJV, WEB, BBE, OEB) using [bible-api.com](https://bible-api.com).
- **Custom Themes**: Built-in themes (Dark, Light, Blue, Red, Green, Nature) with smooth transitions.
- **Verse Preloading**: Save verses to a temporary playlist during service prep.
- **Live Editing**: Edit text on the fly for announcements or custom messages.
- **Smooth Animations**: Professional fade-in effects for verse display.

## Installation

1. Make sure you have [Node.js](https://nodejs.org/) installed.
2. Navigate to the project folder:
   ```bash
   cd scripture-cast
   ```
3. Install dependencies:
   ```bash
   npm install
   ```

## Usage

Run the application:
```bash
npm start
```

### How to Use:

1. **Operator Window** (Your Screen):
   - Enter a Bible reference (e.g., "John 3:16")
   - Select a translation from the dropdown
   - Click "Fetch Verse"
   - Edit the text if needed
   - Click "Show on Screen" to send it to the projector

2. **Presentation Window** (Projector/Secondary Screen):
   - Automatically displays content sent from the operator window
   - Changes themes instantly
   - Shows smooth animations when new verses appear

3. **Themes**:
   - Click the colored circles to change the background theme instantly

4. **Saved Verses**:
   - Fetch a verse, then click "Save Current to List"
   - Click any saved verse in the list to reload it quickly

## Available Bible Translations

- **KJV**: King James Version (Public Domain)
- **WEB**: World English Bible (Public Domain)
- **BBE**: Bible in Basic English (Public Domain)
- **OEB**: Open English Bible

*Note: We use public domain translations to avoid copyright issues during projection.*

## Customization

You can easily add more themes by editing `presentation.html` and adding new CSS classes under the `/* Themes */` section.

## Technical Details

- Built with **Electron**
- Uses **bible-api.com** (Free, no API key required)
- IPC (Inter-Process Communication) for secure window messaging
- Responsive design adapts to any screen resolution

## License

MIT License - Free to use and modify for your church!