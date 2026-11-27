import { Component, OnDestroy, OnInit, inject, signal } from '@angular/core';
import { forkJoin } from 'rxjs';
import { AddonFeature, AddonService, AgentAddOnState } from './addon.service';
import { addOnStatusLabel } from './addon-status';

/** A feature row with the label the page shows for it. */
interface FeatureRow extends AddonFeature {
  status: string;
}

// Lists this agent's add-ons as Locked, Unlocked, Trial until <date> or Ends <date>, with a Buy button on locked
// ones. The lock state comes from this agent's backend (IAgentAddOns); the trial and end dates come from the host's
// add-on list, because the SDK record carries no purchase dates. Signals only: Angular 22
// components are OnPush by default, and signal writes mark the view dirty.
@Component({
  selector: 'sm-addon-demo',
  template: `
    <div class="card"><div class="card-body">
      <div class="d-flex justify-content-between align-items-center mb-1">
        <h4 class="mb-0">Add-on Demo</h4>
        <button class="btn btn-outline-primary btn-sm" (click)="refresh()" [disabled]="busy()">Refresh</button>
      </div>

      @if (loading()) {
        <p>Loading add-ons…</p>
      } @else if (features() === null) {
        <p class="text-muted">Add-ons unavailable.</p>
      } @else if (features()!.length === 0) {
        <p class="text-muted">This agent has no add-ons.</p>
      } @else {
        <ul class="list-group">
          @for (f of features()!; track f.addOnId) {
            <li class="list-group-item d-flex justify-content-between align-items-center">
              <span>
                {{ f.name }}
                <span class="badge ml-1" [class.badge-success]="f.unlocked" [class.badge-secondary]="!f.unlocked">
                  {{ f.status }}
                </span>
              </span>
              @if (!f.unlocked) {
                <button class="btn btn-primary btn-sm" (click)="buy(f)">Buy</button>
              }
            </li>
          }
        </ul>
      }
      @if (notice()) {
        <p class="text-muted mt-1">{{ notice() }}</p>
      }
    </div></div>
  `,
})
export class AddonDemoComponent implements OnInit, OnDestroy {
  private readonly addOns = inject(AddonService);

  readonly features = signal<FeatureRow[] | null>(null);
  readonly loading = signal(true);
  readonly busy = signal(false);
  readonly notice = signal('');
  // Set while a purchase tab is open: coming back to this tab checks in once, so a bought add-on unlocks without Refresh.
  private refreshOnReturn: (() => void) | null = null;

  ngOnInit(): void {
    this.load();
  }

  ngOnDestroy(): void {
    if (this.refreshOnReturn) {
      window.removeEventListener('focus', this.refreshOnReturn);
    }
  }

  private load(): void {
    forkJoin({ features: this.addOns.features(), list: this.addOns.list() }).subscribe(({ features, list }) => {
      this.features.set(features === null ? null : features.map(f => toRow(f, list)));
      this.loading.set(false);
    });
  }

  refresh(): void {
    this.busy.set(true);
    this.notice.set('');
    this.addOns.refresh().subscribe(list => {
      this.busy.set(false);
      if (list === null) {
        this.notice.set('Add-ons unavailable.');
        return;
      }
      this.load();
    });
  }

  buy(feature: AddonFeature): void {
    // With the host token, openPurchase opens the tab inside the click and refreshes when the user comes back.
    if (this.addOns.openPurchase(feature.addOnId)) {
      return;
    }
    // HTTP fallback: open a blank window now, inside the click so popup blockers allow it, then point it at the link.
    const tab = window.open('', '_blank');
    if (tab) {
      tab.opener = null;
    }
    this.addOns.purchaseUrl(feature.addOnId).subscribe(url => {
      if (!url) {
        tab?.close();
        this.notice.set('Purchase is not available for this add-on.');
        return;
      }
      if (tab) {
        tab.location.href = url;
      } else {
        window.open(url, '_blank', 'noopener');
      }
      this.refreshWhenBack();
    });
  }

  private refreshWhenBack(): void {
    if (this.refreshOnReturn) {
      return;
    }
    this.refreshOnReturn = () => {
      window.removeEventListener('focus', this.refreshOnReturn!);
      this.refreshOnReturn = null;
      this.refresh();
    };
    window.addEventListener('focus', this.refreshOnReturn);
  }
}

/** Joins a feature with its host add-on state by id. Without one (older host, list failed) it is Locked or Unlocked. */
function toRow(feature: AddonFeature, list: AgentAddOnState[] | null): FeatureRow {
  const state = list?.find(a => a.id.toLowerCase() === feature.addOnId.toLowerCase());
  return {
    ...feature,
    status: addOnStatusLabel({
      unlocked: feature.unlocked,
      purchaseStatus: state?.purchaseStatus,
      trialEndsAt: state?.trialEndsAt,
      cancelAt: state?.cancelAt,
    }),
  };
}
