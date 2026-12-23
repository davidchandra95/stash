import type { ReactNode, Ref } from 'react'

type Illustration = 'notes' | 'tasks' | 'habits' | 'projects' | 'search' | 'trash'

/** Small, two-tone drawings. The page and the strokes follow the current theme. */
function EmptyDrawing({ kind }: { kind: Illustration }) {
  const page = 'var(--bg-content)'
  const ink = 'var(--accent-text)'
  const wash = 'var(--accent-soft)'
  return (
    <svg
      className="mobile-empty-drawing"
      viewBox="0 0 112 96"
      aria-hidden="true"
      fill="none"
      stroke="currentColor"
      strokeWidth="3"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <ellipse cx="56" cy="82" rx="39" ry="5" stroke="none" fill="var(--fill-2)" />
      {kind === 'habits' ? (
        <>
          <path d="M55 61C51 36 71 17 91 17c1 23-11 39-36 44Z" fill={wash} stroke={ink} />
          <path d="M55 64C39 63 23 54 21 32c20 0 33 11 34 32Z" fill={wash} stroke={ink} />
          <path d="M55 69v-8l20-27M55 62 36 46" stroke={ink} />
          <path d="M35 61h42l-4 16a6 6 0 0 1-6 5H45a6 6 0 0 1-6-5Z" fill={page} />
          <path d="M34 61h44" />
        </>
      ) : kind === 'projects' ? (
        <>
          <path d="M21 68V30q0-6 6-6h17l9 9h30q6 0 6 6v30" fill={wash} />
          <path d="M32 57V40h46v17" fill={page} />
          <path d="M18 49h76l-6 24q-1 5-7 5H31q-6 0-7-5Z" fill={page} />
          <path d="M49 60h14" stroke={ink} />
        </>
      ) : kind === 'trash' ? (
        <>
          <path d="m33 31 4 43q1 6 7 6h24q6 0 7-6l4-43" fill={page} />
          <path d="M27 30h58M45 29v-6q0-4 4-4h14q4 0 4 4v6" />
          <path d="m48 43 1 23m15-23-1 23" stroke={ink} />
        </>
      ) : (
        <>
          <rect
            x="29"
            y="19"
            width="50"
            height="61"
            rx="7"
            transform="rotate(-12 54 50)"
            fill={wash}
            stroke="none"
          />
          <g transform="rotate(6 55 48)">
            <rect x="32" y="15" width="50" height="63" rx="7" fill={page} />
            {kind === 'tasks' ? (
              <>
                <path d="m42 32 3 3 6-7m-9 19 3 3 6-7" stroke={ink} />
                <path d="M58 32h13M58 47h10M43 62h12" />
              </>
            ) : (
              <path d="M43 31h24M43 44h28M43 57h13" />
            )}
          </g>
          {kind === 'tasks' ? (
            <>
              <circle cx="78" cy="66" r="17" fill="var(--accent)" stroke={page} />
              <path d="m71 66 5 5 9-10" stroke="var(--on-accent)" />
            </>
          ) : kind === 'search' ? (
            <>
              <circle cx="72" cy="58" r="14" fill={page} stroke={ink} />
              <path d="m82 69 11 11" strokeWidth="5" stroke={ink} />
            </>
          ) : (
            <path
              d="m61 69 4-12 21-24q4-5 9 0t0 8L73 66Zm5-12 7 8m9-26 8 7"
              fill={page}
              stroke={ink}
            />
          )}
        </>
      )}
      <path
        d="M18 20h8m-4-4v8m84 24h6m-3-3v6"
        stroke={ink}
        strokeWidth="2.5"
        transform="translate(-5 -4)"
      />
    </svg>
  )
}

/** Keep a single create action. On empty pages it sits beside the explanation. */
export default function MobileCollection({
  className = 'mobile-project-scroll',
  scrollRef,
  children,
  empty,
  compose,
}: {
  className?: string
  scrollRef: Ref<HTMLDivElement>
  children: ReactNode
  empty?: { kind: Illustration; title: string; help?: string } | false
  compose: ReactNode
}) {
  return (
    <>
      <div className={className} ref={scrollRef}>
        {children}
        {empty && (
          <div className="mobile-empty">
            <EmptyDrawing kind={empty.kind} />
            <h2>{empty.title}</h2>
            {empty.help && <p>{empty.help}</p>}
            {compose}
          </div>
        )}
      </div>
      {!empty && compose}
    </>
  )
}
