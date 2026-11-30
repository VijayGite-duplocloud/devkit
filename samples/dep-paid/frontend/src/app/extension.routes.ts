import { Routes } from '@angular/router';
import { DepPaidComponent } from './dep-paid.component';

// What the host lazy-loads (manifest frontend.remote.exposedModule = './Extension'). The export must be named Extension.
export const Extension: Routes = [{ path: '', component: DepPaidComponent }];
