"""Offline, multi-view elbow continuity. No optimizer in a running world."""
from math import atan2, cos, degrees, radians, sin
from .mechanics import Path, add, dot, length, mul, sub, unit, view


def swivel(start, end, midpoint, angle):
    """Rotate the pole about the line of the end effectors, preserving both links."""
    u,v,w = unit(sub(end,start))
    x,y,z = delta = sub(midpoint,start)
    cross = (v*z-w*y,w*x-u*z,u*y-v*x)
    axis = (u,v,w)
    theta = radians(angle)
    return add(start,add(add(mul(delta,cos(theta)),mul(cross,sin(theta))),
                         mul(axis,dot(axis,delta)*(1-cos(theta)))))


def distance(point, a, b):
    line = sub(b,a)
    t = min(1.,max(0.,dot(sub(point,a),line)/max(1e-9,dot(line,line))))
    return length(sub(point,add(a,mul(line,t))))


def _candidate(start,end,guide,head,angle):
    mid = swivel(start,end,guide,angle)
    clearance = min(distance(head,start,mid),distance(head,mid,end))
    penalty = (angle/45)**2 + 2*max(0,74-clearance)**2
    turns = []
    for direction in ("side","front","back"):
        a,b,c = (view(v,direction) for v in (start,mid,end))
        for delta in (sub(b,a),sub(c,b)):
            penalty += .14*max(0,(24 if direction=="side" else 21)-length(delta))**2
            turns.append(degrees(atan2(delta[1],delta[0])))
    return penalty,mid,turns,angle


def _step(a,b):
    angular = 0.
    for before,after in zip(a[2],b[2]):
        d = abs((after-before+180)%360-180)
        angular += (d/30)**2 + (max(0,d-29)/6)**2
    dx,dy,dz = (x-y for x,y in zip(a[1],b[1]))
    return angular + (dx*dx+dy*dy+dz*dz)/900


def pole_track(poses, chain):
    """Shortest path through feasible swivel samples; include the loop seam.

    A projected hand can cross the shoulder even when the 3-D solve is valid.
    Select one coherent sequence for *all* camera angles, not one per view.
    """
    layers = [[_candidate(p[chain+"_shoulder"],p[chain+"_hand"],p[chain+"_elbow"],
                          p["skull"],angle) for angle in range(-110,111,5)] for p in poses]
    count = range(len(layers[0]))
    edges = [[[ _step(a,b) for a in layers[i-1]] for b in layer] for i,layer in enumerate(layers)]
    # All arcs cross the first layer exactly once. Reusing the small transition
    # tables makes closing a full cycle inexpensive even with several views.
    best = float("inf")
    for first in count:
        chain_costs = [float("inf")]*len(count)
        chain_costs[first] = layers[0][first][0]
        choices = []
        for pins,weights in zip(layers[1:],edges[1:]):
            previous = chain_costs
            chain_costs = []
            path = []
            for pin,weight in zip(pins,weights):
                costs = [v+w for v,w in zip(previous,weight)]
                val = min(costs)
                path.append(costs.index(val))
                chain_costs.append(val+pin[0])
            choices.append(path)
        value,last = min((v+w,i) for i,(v,w) in enumerate(zip(chain_costs,edges[0][first])))
        if value < best:
            best = value
            route = [last]
            for path in reversed(choices):
                route.append(path[route[-1]])
            result = [layer[n][3] for n,layer in zip(reversed(route),layers)]
    return Path(*enumerate(result),period=len(layers))
