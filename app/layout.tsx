import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "twin-signal — two chains must agree before rescue",
  description:
    "One chain alone cannot trigger a repay. Two independent origin chains must agree inside a freshness window before an authenticated Reactive callback makes a capped, pre-authorized partial repay.",
  icons: { icon: [{ url: "/icon.svg", type: "image/svg+xml" }] },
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
