// Tmavá spouštěcí obrazovka pro nativní obal. Ikona appky je hotový obrázek v AppIcon.appiconset, skript na ni nesahá.
import { chromium } from 'playwright'
const browser = await chromium.launch({ channel: 'chrome' })
const page = await browser.newPage({ viewport: { width: 1024, height: 1024 } })
await page.setViewportSize({ width: 2732, height: 2732 })
await page.setContent('<html><body style="margin:0;width:2732px;height:2732px;background:#08080a"></body></html>')
for (const n of ['splash-2732x2732.png', 'splash-2732x2732-1.png', 'splash-2732x2732-2.png']) await page.screenshot({ path: `ios/App/App/Assets.xcassets/Splash.imageset/${n}` })
await browser.close()
