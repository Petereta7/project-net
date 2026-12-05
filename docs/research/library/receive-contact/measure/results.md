### 18-point grid (box faces, ball centre)

| zone | ball centre (x right, y up, fwd) | box (X,Y,L) | gap@contact Stance+Reach (c0 / c1) | gap Stance no reach | gap@0.05 s ReceiveContact+Reach(w .74) | arms-only IK short by | +lean 10 | +root 0.5 | +root 1.0 | verdict |
|---|---|---|---|---|---|---|---|---|---|---|
| near/low/left | (-4.60, 2.31, -0.40) | (-4.60,-0.80,+0.00) | 0.79 / 0.79 | 2.72 | 1.18 | 4.57 | 4.48 | 4.07 | 3.58 | out of reach (>1 stud root) |
| near/low/centre | (+0.00, 2.31, -0.40) | (+0.00,-0.80,+0.00) | -1.06 / -1.00 | 0.40 | -0.59 | 1.34 | 1.36 | 0.85 | 0.37 | out of reach (>1 stud root) |
| near/low/right | (+4.60, 2.31, -0.40) | (+4.60,-0.80,+0.00) | 0.79 / 0.79 | 2.72 | 1.18 | 4.57 | 4.48 | 4.07 | 3.58 | out of reach (>1 stud root) |
| near/mid/left | (-4.60, 3.00, -0.00) | (-4.60,+0.00,+0.00) | 0.64 / 0.65 | 2.64 | 1.05 | 4.34 | 4.25 | 3.84 | 3.35 | out of reach (>1 stud root) |
| near/mid/centre | (+0.00, 3.00, -0.00) | (+0.00,+0.00,+0.00) | -0.98 / -0.98 | 0.21 | -0.65 | 0.56 | 0.57 | 0.09 | 0.05 | needs root 0.5 |
| near/mid/right | (+4.60, 3.00, -0.00) | (+4.60,+0.00,+0.00) | 0.64 / 0.65 | 2.64 | 1.05 | 4.34 | 4.25 | 3.84 | 3.35 | out of reach (>1 stud root) |
| near/high/left | (-4.60, 3.69, +0.40) | (-4.60,+0.80,+0.00) | 0.68 / 0.70 | 2.72 | 1.11 | 4.25 | 4.16 | 3.78 | 3.26 | out of reach (>1 stud root) |
| near/high/centre | (+0.00, 3.69, +0.40) | (+0.00,+0.80,+0.00) | -0.50 / -0.50 | 0.39 | -0.29 | 0.00 | 0.00 | 0.00 | 0.00 | arms only |
| near/high/right | (+4.60, 3.69, +0.40) | (+4.60,+0.80,+0.00) | 0.68 / 0.70 | 2.72 | 1.11 | 4.25 | 4.16 | 3.78 | 3.26 | out of reach (>1 stud root) |
| far/low/left | (-4.60, 0.81, +2.20) | (-4.60,-0.80,+3.00) | 1.40 / 1.39 | 2.61 | 1.64 | 5.26 | 5.08 | 4.76 | 4.26 | out of reach (>1 stud root) |
| far/low/centre | (+0.00, 0.81, +2.20) | (+0.00,-0.80,+3.00) | -0.34 / -0.35 | -0.11 | -0.10 | 2.76 | 2.56 | 2.26 | 1.77 | out of reach (>1 stud root) |
| far/low/right | (+4.60, 0.81, +2.20) | (+4.60,-0.80,+3.00) | 1.40 / 1.39 | 2.61 | 1.64 | 5.26 | 5.08 | 4.76 | 4.26 | out of reach (>1 stud root) |
| far/mid/left | (-4.60, 1.50, +2.60) | (-4.60,+0.00,+3.00) | 1.27 / 1.26 | 2.53 | 1.48 | 5.01 | 4.81 | 4.51 | 4.01 | out of reach (>1 stud root) |
| far/mid/centre | (+0.00, 1.50, +2.60) | (+0.00,+0.00,+3.00) | -0.58 / -0.59 | -0.31 | -0.41 | 2.30 | 2.09 | 1.81 | 1.32 | out of reach (>1 stud root) |
| far/mid/right | (+4.60, 1.50, +2.60) | (+4.60,+0.00,+3.00) | 1.27 / 1.26 | 2.53 | 1.48 | 5.01 | 4.81 | 4.51 | 4.01 | out of reach (>1 stud root) |
| far/high/left | (-4.60, 2.19, +3.00) | (-4.60,+0.80,+3.00) | 1.29 / 1.28 | 2.60 | 1.47 | 4.85 | 4.62 | 4.35 | 3.85 | out of reach (>1 stud root) |
| far/high/centre | (+0.00, 2.19, +3.00) | (+0.00,+0.80,+3.00) | -0.52 / -0.54 | -0.00 | -0.40 | 1.98 | 1.75 | 1.49 | 1.00 | out of reach (>1 stud root) |
| far/high/right | (+4.60, 2.19, +3.00) | (+4.60,+0.80,+3.00) | 1.29 / 1.28 | 2.60 | 1.47 | 4.85 | 4.62 | 4.35 | 3.85 | out of reach (>1 stud root) |

### Entry shell (armed receive fires here: box + ball radius, client tolerance 0)

| zone | ball centre (x right, y up, fwd) | box (X,Y,L) | gap@contact Stance+Reach (c0 / c1) | gap Stance no reach | gap@0.05 s ReceiveContact+Reach(w .74) | arms-only IK short by | +lean 10 | +root 0.5 | +root 1.0 | verdict |
|---|---|---|---|---|---|---|---|---|---|---|
| top-entry back/left | (-4.60, 5.50, -0.86) | (-4.60,+1.74,-2.00) | 1.70 / 1.70 | 4.06 | 2.10 | 4.53 | 4.45 | 4.03 | 3.54 | out of reach (>1 stud root) |
| top-entry back/left-in | (-2.30, 5.50, -0.86) | (-2.30,+1.74,-2.00) | 0.55 / 0.55 | 2.85 | 1.18 | 2.48 | 2.44 | 1.99 | 1.50 | out of reach (>1 stud root) |
| top-entry back/centre | (+0.00, 5.50, -0.86) | (+0.00,+1.74,-2.00) | 0.25 / 0.25 | 2.60 | 1.06 | 0.69 | 0.47 | 0.22 | 0.05 | needs root 1.0 |
| top-entry back/right-in | (+2.30, 5.50, -0.86) | (+2.30,+1.74,-2.00) | 0.55 / 0.55 | 2.85 | 1.18 | 2.48 | 2.44 | 1.99 | 1.50 | out of reach (>1 stud root) |
| top-entry back/right | (+4.60, 5.50, -0.86) | (+4.60,+1.74,-2.00) | 1.70 / 1.70 | 4.06 | 2.10 | 4.53 | 4.45 | 4.03 | 3.54 | out of reach (>1 stud root) |
| top-entry near/left | (-4.60, 4.50, +0.87) | (-4.60,+1.74,+0.00) | 0.94 / 0.94 | 2.99 | 1.37 | 4.32 | 4.23 | 3.82 | 3.33 | out of reach (>1 stud root) |
| top-entry near/left-in | (-2.30, 4.50, +0.87) | (-2.30,+1.74,+0.00) | -0.36 / -0.30 | 1.35 | 0.03 | 2.07 | 1.75 | 1.57 | 1.07 | out of reach (>1 stud root) |
| top-entry near/centre | (+0.00, 4.50, +0.87) | (+0.00,+1.74,+0.00) | -0.33 / -0.33 | 0.95 | -0.17 | 0.48 | 0.26 | 0.01 | 0.01 | needs root 0.5 |
| top-entry near/right-in | (+2.30, 4.50, +0.87) | (+2.30,+1.74,+0.00) | -0.36 / -0.30 | 1.35 | -0.01 | 2.07 | 1.75 | 1.57 | 1.07 | out of reach (>1 stud root) |
| top-entry near/right | (+4.60, 4.50, +0.87) | (+4.60,+1.74,+0.00) | 0.94 / 0.94 | 2.99 | 1.37 | 4.32 | 4.23 | 3.82 | 3.33 | out of reach (>1 stud root) |
| top-entry platform/left | (-4.60, 3.62, +2.39) | (-4.60,+1.74,+1.76) | 1.04 / 1.04 | 2.67 | 1.22 | 4.36 | 4.09 | 3.86 | 3.36 | out of reach (>1 stud root) |
| top-entry platform/left-in | (-2.30, 3.62, +2.39) | (-2.30,+1.74,+1.76) | -0.33 / -0.26 | 0.81 | -0.29 | 2.17 | 1.91 | 1.67 | 1.18 | out of reach (>1 stud root) |
| top-entry platform/centre | (+0.00, 3.62, +2.39) | (+0.00,+1.74,+1.76) | -0.38 / -0.38 | 0.29 | -0.34 | 0.62 | 0.39 | 0.14 | 0.05 | needs root 1.0 |
| top-entry platform/right-in | (+2.30, 3.62, +2.39) | (+2.30,+1.74,+1.76) | -0.33 / -0.26 | 0.81 | -0.29 | 2.17 | 1.91 | 1.67 | 1.18 | out of reach (>1 stud root) |
| top-entry platform/right | (+4.60, 3.62, +2.39) | (+4.60,+1.74,+1.76) | 1.04 / 1.04 | 2.67 | 1.22 | 4.36 | 4.09 | 3.86 | 3.36 | out of reach (>1 stud root) |
| top-entry far/left | (-4.60, 3.00, +3.47) | (-4.60,+1.74,+3.00) | 1.50 / 1.53 | 2.89 | 1.64 | 4.78 | 4.52 | 4.28 | 3.78 | out of reach (>1 stud root) |
| top-entry far/left-in | (-2.30, 3.00, +3.47) | (-2.30,+1.74,+3.00) | 0.18 / 0.16 | 1.18 | 0.22 | 2.89 | 2.64 | 2.39 | 1.90 | out of reach (>1 stud root) |
| top-entry far/centre | (+0.00, 3.00, +3.47) | (+0.00,+1.74,+3.00) | -0.21 / -0.22 | 0.71 | -0.06 | 1.83 | 1.60 | 1.34 | 0.85 | out of reach (>1 stud root) |
| top-entry far/right-in | (+2.30, 3.00, +3.47) | (+2.30,+1.74,+3.00) | 0.18 / 0.16 | 1.18 | 0.22 | 2.89 | 2.64 | 2.39 | 1.90 | out of reach (>1 stud root) |
| top-entry far/right | (+4.60, 3.00, +3.47) | (+4.60,+1.74,+3.00) | 1.50 / 1.53 | 2.89 | 1.64 | 4.78 | 4.52 | 4.28 | 3.78 | out of reach (>1 stud root) |
| front-entry low/left | (-4.60, 0.34, +3.01) | (-4.60,-0.80,+3.94) | 1.97 / 1.96 | 3.01 | 2.18 | 5.73 | 5.53 | 5.23 | 4.73 | out of reach (>1 stud root) |
| front-entry low/centre | (+0.00, 0.34, +3.01) | (+0.00,-0.80,+3.94) | 0.49 / 0.48 | 0.74 | 0.73 | 3.51 | 3.30 | 3.02 | 2.52 | out of reach (>1 stud root) |
| front-entry low/right | (+4.60, 0.34, +3.01) | (+4.60,-0.80,+3.94) | 1.97 / 1.96 | 3.01 | 2.18 | 5.73 | 5.53 | 5.23 | 4.73 | out of reach (>1 stud root) |
| front-entry mid/left | (-4.60, 1.03, +3.41) | (-4.60,+0.00,+3.94) | 1.85 / 1.83 | 2.94 | 2.03 | 5.49 | 5.27 | 4.99 | 4.49 | out of reach (>1 stud root) |
| front-entry mid/centre | (+0.00, 1.03, +3.41) | (+0.00,+0.00,+3.94) | 0.29 / 0.28 | 0.63 | 0.49 | 3.13 | 2.91 | 2.64 | 2.14 | out of reach (>1 stud root) |
| front-entry mid/right | (+4.60, 1.03, +3.41) | (+4.60,+0.00,+3.94) | 1.85 / 1.83 | 2.94 | 2.03 | 5.49 | 5.27 | 4.99 | 4.49 | out of reach (>1 stud root) |
| front-entry high/left | (-4.60, 1.72, +3.81) | (-4.60,+0.80,+3.94) | 1.85 / 1.85 | 3.01 | 2.01 | 5.33 | 5.09 | 4.83 | 4.33 | out of reach (>1 stud root) |
| front-entry high/centre | (+0.00, 1.72, +3.81) | (+0.00,+0.80,+3.94) | 0.29 / 0.27 | 0.81 | 0.46 | 2.88 | 2.64 | 2.38 | 1.89 | out of reach (>1 stud root) |
| front-entry high/right | (+4.60, 1.72, +3.81) | (+4.60,+0.80,+3.94) | 1.85 / 1.85 | 3.01 | 2.01 | 5.33 | 5.09 | 4.83 | 4.33 | out of reach (>1 stud root) |
| side-entry near/left | (-5.54, 3.00, -0.00) | (-5.54,+0.00,+0.00) | 1.54 / 1.55 | 3.51 | 1.91 | 5.26 | 5.17 | 4.76 | 4.27 | out of reach (>1 stud root) |
| side-entry far/left | (-5.54, 1.50, +2.60) | (-5.54,+0.00,+3.00) | 2.06 / 2.09 | 3.42 | 2.29 | 5.83 | 5.63 | 5.33 | 4.83 | out of reach (>1 stud root) |
| side-entry near/right | (+5.54, 3.00, -0.00) | (+5.54,+0.00,+0.00) | 1.54 / 1.55 | 3.51 | 1.91 | 5.26 | 5.17 | 4.76 | 4.27 | out of reach (>1 stud root) |
| side-entry far/right | (+5.54, 1.50, +2.60) | (+5.54,+0.00,+3.00) | 2.06 / 2.09 | 3.42 | 2.29 | 5.83 | 5.63 | 5.33 | 4.83 | out of reach (>1 stud root) |

### Dense grid (9 x 5 x 9 = 405 ball centres through the un-inflated box)

- platform reachable (IK miss <= 0.1 stud): arms only 3/405 (1 %), + lean 10 deg 3 (1 %), + root 0.5 8 (2 %), + root 1.0 16 (4 %)
- as built, contact frame (Stance c0 + ArmReach w 1): gap median -0.09, p10 -0.97, p90 1.25, within +-0.25 stud 15 %, > 1 stud 13 %
- as built, contact key 0.05 s later (ReceiveContact + ArmReach w .74, to the frozen point): median 0.30, p10 -0.85, p90 1.58, within +-0.25 21 %
- ball centre inside an arm reach sphere (r 4.61 round a shoulder, so pre-reach weight can be 1 at the touch): 385/405

### Realistic entries (straight-line approach from the front, ball centre path aimed at a box point)

| descent | aim (X, L on mid-plane) | entry face | entry ball centre (x, y, fwd) | box (X,Y,L) | gap@contact Stance+Reach | gap no reach | arms-only short by |
|---|---|---|---|---|---|---|---|
| 20 deg | (+0.0, +0.00) | top/bottom | (+0.00, 3.78, +2.13) | (+0.00,+1.74,+1.46) | -0.28 | 0.30 | 0.33 |
| 20 deg | (+0.0, +1.76) | top/bottom | (+0.00, 2.90, +3.66) | (+0.00,+1.74,+3.22) | -0.06 | 0.83 | 2.05 |
| 20 deg | (+2.3, +1.00) | top/bottom | (+2.30, 3.28, +3.00) | (+2.30,+1.74,+2.46) | -0.12 | 0.94 | 2.53 |
| 20 deg | (+4.0, +1.00) | top/bottom | (+4.00, 3.28, +3.00) | (+4.00,+1.74,+2.46) | 0.80 | 2.23 | 4.00 |
| 20 deg | (+0.0, -1.50) | top/bottom | (+0.00, 4.53, +0.83) | (+0.00,+1.74,-0.04) | -0.64 | 0.98 | 0.52 |
| 40 deg | (+0.0, +0.00) | top/bottom | (+0.00, 4.19, +1.42) | (+0.00,+1.74,+0.63) | -0.19 | 0.57 | 0.00 |
| 40 deg | (+0.0, +1.76) | top/bottom | (+0.00, 3.31, +2.94) | (+0.00,+1.74,+2.39) | -0.49 | 0.44 | 1.24 |
| 40 deg | (+2.3, +1.00) | top/bottom | (+2.30, 3.69, +2.28) | (+2.30,+1.74,+1.63) | -0.34 | 0.80 | 2.12 |
| 40 deg | (+4.0, +1.00) | top/bottom | (+4.00, 3.69, +2.28) | (+4.00,+1.74,+1.63) | 0.53 | 2.14 | 3.74 |
| 40 deg | (+0.0, -1.50) | top/bottom | (+0.00, 4.94, +0.12) | (+0.00,+1.74,-0.87) | -0.21 | 1.62 | 0.42 |
| 60 deg | (+0.0, +0.00) | top/bottom | (+0.00, 4.50, +0.87) | (+0.00,+1.74,+0.00) | -0.33 | 0.95 | 0.48 |
| 60 deg | (+0.0, +1.76) | top/bottom | (+0.00, 3.62, +2.39) | (+0.00,+1.74,+1.76) | -0.38 | 0.29 | 0.62 |
| 60 deg | (+2.3, +1.00) | top/bottom | (+2.30, 4.00, +1.73) | (+2.30,+1.74,+1.00) | -0.34 | 0.90 | 1.96 |
| 60 deg | (+4.0, +1.00) | top/bottom | (+4.00, 4.00, +1.73) | (+4.00,+1.74,+1.00) | 0.41 | 2.19 | 3.65 |
| 60 deg | (+0.0, -1.50) | top/bottom | (+0.00, 5.25, -0.43) | (+0.00,+1.74,-1.50) | -0.06 | 2.16 | 0.22 |

PERFECT zone half-extents (0.35 x (half + r + HitTolerance 1.0)): X 2.29, Y 0.96, L 1.73
  perfect sample box (+0.00,+0.00,+0.00) world (+0.00,3.00,fwd -0.00): gap Stance+Reach -0.98, Stance raw 0.21, arms-only short 0.56
  perfect sample box (+0.00,+0.96,+1.73) world (+0.00,2.97,fwd +1.98): gap Stance+Reach -0.50, Stance raw -0.49, arms-only short 0.76
  perfect sample box (+0.00,+0.00,+1.73) world (+0.00,2.14,fwd +1.50): gap Stance+Reach -1.14, Stance raw -1.41, arms-only short 1.30
  perfect sample box (+0.00,+0.96,+1.76) world (+0.00,2.95,fwd +2.00): gap Stance+Reach -0.51, Stance raw -0.48, arms-only short 0.79
  armed entry on the top face: centreDistance = 0.63 (perfect <= 0.35, good <= 0.75)
  armed entry on the front face: centreDistance = 0.80 (perfect <= 0.35, good <= 0.75)
  armed entry on the side face: centreDistance = 0.85 (perfect <= 0.35, good <= 0.75)

Arm geometry: straight arm shoulder->hand centre 1.682; shoulder->wrist 1.570; shoulder->platform zone 1.152..1.428; reach sphere 4.61
Post weight at the contact key: 0.741
