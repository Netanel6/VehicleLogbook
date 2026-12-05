import type { Metadata } from 'next';
import Image from 'next/image';
import Link from 'next/link';
import { product } from '@/core/config/product';
import './globals.css';
export const metadata: Metadata = {
  title: { default: product.name, template: `%s · ${product.name}` },
  description: product.description,
};
export default function RootLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <body>
        <a className="skipLink" href="#main">
          Skip to content
        </a>
        <header className="siteHeader">
          <Link
            href="/shifts"
            className="brand"
            aria-label={`${product.name} — home`}
          >
            <Image
              src="/icon.svg"
              alt=""
              width={36}
              height={36}
              className="brandMark"
              unoptimized
            />
            {product.name}
            <span className="brandPeriod">.</span>
          </Link>
          <nav aria-label="Main navigation">
            <Link href="/shifts">Shift administration</Link>
          </nav>
        </header>
        <main id="main" tabIndex={-1}>
          {children}
        </main>
        <footer className="siteFooter">
          <span>
            {product.name}
            <span className="brandPeriod">.</span>
          </span>
          <p>Good things. Everyday.</p>
          <a href="#main">Back to top ↑</a>
        </footer>
      </body>
    </html>
  );
}
