import { Routes } from '@angular/router';
import { DepFreeComponent } from './dep-free.component';

// What the host lazy-loads (manifest frontend.remote.exposedModule = './Extension'). The export must be named Extension.
export const Extension: Routes = [{ path: '', component: DepFreeComponent }];
