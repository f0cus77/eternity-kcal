// iOS ikona (1024, neprůhledná – iOS si zaoblení dělá sám) a tmavý splash pro nativní obal.
import { chromium } from 'playwright'
import fs from 'node:fs'
const icon = fs.readFileSync('public/pwa-icon-1024.png').toString('base64')
const browser = await chromium.launch({ channel: 'chrome' })
const page = await browser.newPage({ viewport: { width: 1024, height: 1024 } })
await page.setContent(`<html><body style="margin:0;background:#0e0d12"><img src="data:image/png;base64,${icon}" style="display:block;width:1024px;height:1024px"></body></html>`)
await page.screenshot({ path: 'ios/App/App/Assets.xcassets/AppIcon.appiconset/AppIcon-512@2x.png' })
await page.setViewportSize({ width: 2732, height: 2732 })
await page.setContent('<html><body style="margin:0;width:2732px;height:2732px;background:#0e0d12"></body></html>')
for (const n of ['splash-2732x2732.png', 'splash-2732x2732-1.png', 'splash-2732x2732-2.png']) await page.screenshot({ path: `ios/App/App/Assets.xcassets/Splash.imageset/${n}` })
await browser.close()
