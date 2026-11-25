import { Routes } from '@angular/router';
import { DepBaseComponent } from './dep-base.component';

// What the host lazy-loads (manifest frontend.remote.exposedModule = './Extension'). The export must be named Extension.
export const Extension: Routes = [{ path: '', component: DepBaseComponent }];
