const stamp = new Intl.DateTimeFormat('en-US', { month: 'short', day: 'numeric' })
const time = new Intl.DateTimeFormat('en-US', { hour: 'numeric', minute: '2-digit' })

/** "today at 3:05 PM", or "Nov 7" for an earlier day: the Created and Edited footers. */
export function when(timestamp: number) {
  const date = new Date(timestamp)
  return new Date().toDateString() === date.toDateString()
    ? `today at ${time.format(date)}`
    : stamp.format(date)
}
