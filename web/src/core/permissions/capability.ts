/**
 * A discrete thing a member might be allowed to do. Deliberately fine-grained, splitting
 * "own" from "any" (e.g. `expenseEditOwn` vs `expenseEditAny`) — "can edit their own
 * expense" and "can edit anyone's expense" are genuinely different powers, and
 * collapsing them is how a traveller ends up able to rewrite the organiser's numbers.
 */
export type Capability =
  // Trip
  | 'tripEdit' | 'tripArchive' | 'tripDelete' | 'tripTransferOwnership'
  // Membership
  | 'memberInvite' | 'memberRemove' | 'memberChangeRole' | 'memberEditOwnProfile'
  // Itinerary
  | 'itineraryCreate' | 'itineraryReorder'
  | 'itineraryEditOwn' | 'itineraryEditAny' | 'itineraryDeleteOwn' | 'itineraryDeleteAny'
  // Suggestions
  | 'suggestionCreate' | 'suggestionVote' | 'suggestionComment' | 'suggestionDecide'
  // Expenses
  | 'expenseView' | 'expenseCreate'
  | 'expenseEditOwn' | 'expenseEditAny' | 'expenseDeleteOwn' | 'expenseDeleteAny'
  | 'settlementRecord' | 'expenseReportExport'
  // Social
  | 'chatPost' | 'photoUpload'

export const ALL_CAPABILITIES: Capability[] = [
  'tripEdit', 'tripArchive', 'tripDelete', 'tripTransferOwnership',
  'memberInvite', 'memberRemove', 'memberChangeRole', 'memberEditOwnProfile',
  'itineraryCreate', 'itineraryReorder',
  'itineraryEditOwn', 'itineraryEditAny', 'itineraryDeleteOwn', 'itineraryDeleteAny',
  'suggestionCreate', 'suggestionVote', 'suggestionComment', 'suggestionDecide',
  'expenseView', 'expenseCreate',
  'expenseEditOwn', 'expenseEditAny', 'expenseDeleteOwn', 'expenseDeleteAny',
  'settlementRecord', 'expenseReportExport',
  'chatPost', 'photoUpload',
]
