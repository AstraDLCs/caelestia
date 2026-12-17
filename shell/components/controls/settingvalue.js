.pragma library

function same(a, b) {
    if (a === b)
        return true;
    if (typeof a === "number" && typeof b === "number")
        return Math.abs(a - b) <= 0.005;
    if (a === null || a === undefined || b === null || b === undefined)
        return (a === null || a === undefined) && (b === null || b === undefined);
    if (Array.isArray(a) || Array.isArray(b)) {
        if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length)
            return false;
        for (let i = 0; i < a.length; i++) {
            if (!same(a[i], b[i]))
                return false;
        }
        return true;
    }
    if (typeof a === "object" && typeof b === "object") {
        const left = Object.keys(a);
        const right = Object.keys(b);
        if (left.length !== right.length)
            return false;
        for (const key of left) {
            if (!Object.prototype.hasOwnProperty.call(b, key) || !same(a[key], b[key]))
                return false;
        }
        return true;
    }
    return false;
}
