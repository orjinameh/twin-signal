import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "twin-signal — two chains must agree before rescue",
  description:
    "One chain lying cannot spend your money. Two independent origin chains must agree inside a freshness window before an authenticated Reactive callback rescues a lending position from a price wick.",
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>
        <a href="#main" className="skip-link">
          Skip to main content
        </a>
        {children}
      </body>
    </html>
  );
}
