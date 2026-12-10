import type { CapacitorConfig } from '@capacitor/cli'

// Nativní iOS obal Eternity. Načítá živou verzi z Vercelu: každý deploy se projeví bez přeinstalace
// a AI zápis jde dál přes /api/analyze na Vercelu (Gemini klíč zůstává na serveru, ne v telefonu).
const config: CapacitorConfig = {
  appId: 'app.eternity.kcal',
  appName: 'Eternity',
  webDir: 'dist',
  backgroundColor: '#1b1a1f',
  server: {
    url: 'https://kcal-topaz.vercel.app',
    allowNavigation: ['kcal-topaz.vercel.app'],
  },
  ios: {
    contentInset: 'never',
    backgroundColor: '#1b1a1f',
    allowsLinkPreview: false,
  },
  plugins: {
    StatusBar: { style: 'DEFAULT', overlaysWebView: true },
  },
}

export default config
