export default function Home() {
  const stack = [
    { name: "Next.js", detail: "App Router, server components" },
    { name: "React 19", detail: "Client and server UI" },
    { name: "TypeScript", detail: "Strict mode enabled" },
    { name: "Tailwind CSS v4", detail: "Utility-first styling" },
  ];

  return (
    <main className="mx-auto flex min-h-screen w-full max-w-3xl flex-col justify-center gap-10 px-6 py-20">
      <header className="space-y-4">
        <p className="text-sm font-medium uppercase tracking-widest text-neutral-500">
          Campus
        </p>
        <h1 className="text-4xl font-semibold tracking-tight sm:text-5xl">
          Your app is running.
        </h1>
        <p className="max-w-xl text-lg leading-relaxed text-neutral-600 dark:text-neutral-400">
          This is a fresh Next.js project. Edit{" "}
          <code className="rounded bg-neutral-100 px-1.5 py-0.5 font-mono text-sm dark:bg-neutral-800">
            src/app/page.tsx
          </code>{" "}
          and the page updates instantly.
        </p>
      </header>

      <ul className="grid gap-3 sm:grid-cols-2">
        {stack.map((item) => (
          <li
            key={item.name}
            className="rounded-lg border border-neutral-200 p-4 dark:border-neutral-800"
          >
            <p className="font-medium">{item.name}</p>
            <p className="text-sm text-neutral-600 dark:text-neutral-400">
              {item.detail}
            </p>
          </li>
        ))}
      </ul>

      <footer className="text-sm text-neutral-500">
        Scaffolded in{" "}
        <span className="font-mono">~/Desktop/Campus</span>
      </footer>
    </main>
  );
}
