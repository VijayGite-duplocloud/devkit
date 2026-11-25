import { Component, OnDestroy, OnInit, inject, signal } from '@angular/core';
import { AddonFeature, AddonService } from './addon.service';

// Lists this agent's add-ons with Locked / Unlocked and a Buy button on locked ones. Signals only: Angular 22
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
                  {{ f.unlocked ? 'Unlocked' : 'Locked' }}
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

  readonly features = signal<AddonFeature[] | null>(null);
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
    this.addOns.features().subscribe(f => {
      this.features.set(f);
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
    this.addOns.purchaseUrl(feature.addOnId).subscribe(url => {
      if (!url) {
        this.notice.set('Purchase is not available for this add-on.');
        return;
      }
      window.open(url, '_blank', 'noopener');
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
