import { Injectable, inject } from '@angular/core';
import { Observable, of } from 'rxjs';
import { catchError, map } from 'rxjs/operators';

// Host-provided string DI tokens (no @common-lib import).
export const REMOTE_DuploHttpClient = 'REMOTE_DuploHttpClient';
export const REMOTE_UserSession = 'REMOTE_UserSession';
// Offered by hosts that support agent add-ons. Optional: an older host does not provide it.
export const REMOTE_AgentAddOns = 'REMOTE_AgentAddOns';

const EXTENSION_ID = 'duplo.samples.addon-demo';

/** The state of one add-on, as the host token and the add-on HTTP endpoint return it. */
export interface AgentAddOnState {
  id: string;
  name: string;
  description?: string | null;
  unlocked: boolean;
  /** The console's purchase status, e.g. "trialing" or "active". Null when there is no purchase. */
  purchaseStatus?: string | null;
  /** When the free trial ends (ISO 8601), set while purchaseStatus is "trialing". */
  trialEndsAt?: string | null;
  /** When a cancelled subscription ends (ISO 8601), if it is set to end. */
  cancelAt?: string | null;
  purchaseUrl?: string | null;
}

/** One row of this agent's own features endpoint (see backend/AddonDemoFeaturesController.cs). */
export interface AddonFeature {
  addOnId: string;
  name: string;
  unlocked: boolean;
  /** The console's purchase status, e.g. "trialing" or "active". Null when there is no purchase. */
  purchaseStatus?: string | null;
  /** When the free trial ends (ISO 8601), set while purchaseStatus is "trialing". */
  trialEndsAt?: string | null;
  /** When a cancelled subscription ends (ISO 8601), if it is set to end. */
  cancelAt?: string | null;
}

/**
 * Reads add-on state two ways. The REMOTE_AgentAddOns token is used when the host offers it; otherwise the same
 * data comes straight from the studio's add-on endpoint through the host HttpClient. If neither answers, the
 * methods return null and the page says add-ons are unavailable.
 */
@Injectable({ providedIn: 'root' })
export class AddonService {
  private readonly http = inject<any>(REMOTE_DuploHttpClient as any);
  private readonly session = inject<any>(REMOTE_UserSession as any);
  private readonly token = inject<any>(REMOTE_AgentAddOns as any, { optional: true });

  /** True when the host provides the REMOTE_AgentAddOns token. */
  get hasToken(): boolean {
    return !!this.token;
  }

  private workspaceId(): string {
    return this.session?.tenant?.TenantId ?? '';
  }

  private unwrap = (r: any) => (r && r.data !== undefined ? r.data : r);

  private addOnsUrl(): string {
    return `/v1/aiservicedesk/extensions/${EXTENSION_ID}/add-ons`;
  }

  /** The features this agent reports, with the lock state and trial or end date its backend sees. Null when the endpoint fails. */
  features(): Observable<AddonFeature[] | null> {
    const url = `/v1/aiservicedesk/user/data/workspaces/${this.workspaceId()}/environment/extensions/addon-demo/features`;
    return this.http.get(url).pipe(
      map((r: any) => (this.unwrap(r) ?? []) as AddonFeature[]),
      catchError(() => of(null)),
    );
  }

  /** Every add-on with its purchase link, from the token or the HTTP fallback. Null when unavailable. */
  list(): Observable<AgentAddOnState[] | null> {
    const source: Observable<any> = this.token ? this.token.list() : this.http.get(this.addOnsUrl());
    return source.pipe(
      map((r: any) => (this.unwrap(r) ?? []) as AgentAddOnState[]),
      catchError(() => of(null)),
    );
  }

  /** Re-reads the add-ons from the console (at most once every 30 seconds) and returns the list. Null when unavailable. */
  refresh(): Observable<AgentAddOnState[] | null> {
    const source: Observable<any> = this.token ? this.token.refresh() : this.http.post(`${this.addOnsUrl()}/refresh`, {});
    return source.pipe(
      map((r: any) => (this.unwrap(r) ?? []) as AgentAddOnState[]),
      catchError(() => of(null)),
    );
  }

  /** Opens the purchase tab through the host token and returns true. Returns false when the host has no token. */
  openPurchase(addOnId: string): boolean {
    if (!this.token?.openPurchase) {
      return false;
    }
    this.token.openPurchase(addOnId);
    return true;
  }

  /** Where an administrator buys the add-on, or null when purchase is not available. */
  purchaseUrl(addOnId: string): Observable<string | null> {
    if (this.token) {
      return (this.token.purchaseUrl(addOnId) as Observable<string | null>).pipe(catchError(() => of(null)));
    }
    return this.list().pipe(map(list => list?.find(a => a.id === addOnId)?.purchaseUrl || null));
  }
}
