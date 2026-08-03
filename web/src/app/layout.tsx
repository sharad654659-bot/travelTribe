import type { Metadata, Viewport } from 'next'
import type { ReactNode } from 'react'
import '../index.css'
import { RootGate } from './RootGate'

export const metadata: Metadata = {
  title: 'Travel Tribe',
  icons: { icon: '/favicon.svg' },
}

export const viewport: Viewport = {
  width: 'device-width',
  initialScale: 1,
}

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en">
      <body>
        <RootGate>{children}</RootGate>
      </body>
    </html>
  )
}
