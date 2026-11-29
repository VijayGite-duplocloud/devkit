/** The purchase fields of one add-on that decide its label. All but `unlocked` may be missing on older hosts. */
export interface AddOnStatusFields {
  unlocked: boolean;
  purchaseStatus?: string | null;
  trialEndsAt?: string | null;
  cancelAt?: string | null;
}

// The dates are UTC, so they are shown in UTC: a midnight-UTC end date would otherwise read as the day before.
const formatDate = (value: string): string =>
  new Date(value).toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric', timeZone: 'UTC' });

/**
 * Locked, Ends <date>, Trial until <date>, or Unlocked: the same words, in the same order of precedence, as the
 * License tab in the Duplo UI.
 */
export function addOnStatusLabel(addOn: AddOnStatusFields): string {
  if (!addOn.unlocked) {
    return 'Locked';
  }
  if (addOn.cancelAt) {
    return `Ends ${formatDate(addOn.cancelAt)}`;
  }
  if (addOn.trialEndsAt && (addOn.purchaseStatus ?? '').toLowerCase() === 'trialing') {
    return `Trial until ${formatDate(addOn.trialEndsAt)}`;
  }
  return 'Unlocked';
}
