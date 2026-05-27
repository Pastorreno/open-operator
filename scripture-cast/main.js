const { app, BrowserWindow, ipcMain, screen } = require('electron');
const path = require('path');

let mainWindow;
let presentationWindow;

function createWindows() {
    // Get screen dimensions to place windows correctly
    const displays = screen.getAllDisplays();
    // Assume secondary display is index 1, fallback to 0 if only one screen
    const mainDisplay = displays[0];
    const secondaryDisplay = displays.length > 1 ? displays[1] : displays[0];

    // 1. Operator Window (Main)
    mainWindow = new BrowserWindow({
        width: 1000,
        height: 800,
        webPreferences: {
            nodeIntegration: true,
            contextIsolation: false
        },
        title: "ScriptureCast - Operator"
    });

    mainWindow.loadFile('operator.html');

    // 2. Presentation Window (Secondary Screen)
    presentationWindow = new BrowserWindow({
        x: secondaryDisplay.bounds.x,
        y: secondaryDisplay.bounds.y,
        width: secondaryDisplay.bounds.width,
        height: secondaryDisplay.bounds.height,
        frame: false, // No borders
        alwaysOnTop: true,
        backgroundColor: '#000000',
        webPreferences: {
            nodeIntegration: true,
            contextIsolation: false
        },
        show: false // Start hidden until content is ready
    });

    presentationWindow.loadFile('presentation.html');
    
    // Once loaded, show the presentation window
    presentationWindow.once('ready-to-show', () => {
        presentationWindow.show();
    });
}

app.whenReady().then(createWindows);

// IPC Handlers for communication between windows
ipcMain.handle('fetch-verse', async (event, { reference, version }) => {
    try {
        // Using bible-api.com (Free, no key needed)
        const response = await fetch(`https://bible-api.com/${reference}?translation=${version}`);
        const data = await response.json();
        
        if (data.error) {
            return { error: data.error };
        }
        return { 
            reference: data.reference, 
            text: data.text, 
            translation: data.translation_name 
        };
    } catch (error) {
        return { error: error.message };
    }
});

ipcMain.on('update-display', (event, data) => {
    if (presentationWindow) {
        presentationWindow.webContents.send('display-update', data);
    }
});

ipcMain.on('clear-display', () => {
    if (presentationWindow) {
        presentationWindow.webContents.send('display-clear');
    }
});

ipcMain.on('set-theme', (event, theme) => {
    if (presentationWindow) {
        presentationWindow.webContents.send('set-theme', theme);
    }
});