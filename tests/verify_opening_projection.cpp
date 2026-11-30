// Independent integer oracle for the three-runner, same-lane, age-two base profile.
// Verification only. The game and production solver are implemented in Roc.
// Build with c++ -O3 -std=c++17 tests/verify_opening_projection.cpp -o /tmp/opening-audit
#include <algorithm>
#include <array>
#include <cassert>
#include <cstdint>
#include <iostream>
#include <map>
#include <string>
#include <unordered_map>
#include <vector>

using Mass = std::uint64_t;
using Triple = std::array<int, 3>;
using Programme = std::array<int, 12>;
const std::map<std::string, Programme> programmes = {
    {"Figaro", {4,3,2,3,2,3,4,1,4,3,2,1}},
    {"Caruso", {1,2,3,3,4,2,4,3,1,3,2,4}},
    {"Tristan", {4,3,2,2,2,3,2,4,2,3,1,4}},
    {"Rigoletto", {3,2,3,4,4,2,3,1,1,3,2,4}},
    {"Isolde", {4,1,2,3,3,4,2,3,1,4,2,3}}
};
const std::array<int,14> cards = {1,6,7,8,9,10,11,12,15,16,17,18,19,20};
const std::array<int,14> initial_counts = {5,1,1,1,1,1,1,3,1,1,1,1,1,1};
const Mass permutations = 2432902008176640000ULL;
std::array<Programme,3> order;

// For each waiting horse the threshold gives the maximum number of horses
// strictly behind before it can resume. -1 is free, a fallen horse requires 0.
struct State {
    Triple pos = {0,0,0};
    Triple release = {-1,-1,-1};
    int round = 0, slot = 0, steady = 0, skip = 0;
    int movement = 0; // positive after landing on blue, negative before proposed finish
    int terminal = -1;
    auto fields() const {return std::tie(pos,release,round,slot,steady,skip,movement);}
    bool operator<(const State& other) const {return fields() < other.fields();}
};

int behind(const State& s, int i) {
    int n = 0;
    for (int p : s.pos) if (p >= 0 && p < s.pos[i]) ++n;
    return n;
}
void refresh(State& s) {
    for (int i=0; i<3; ++i)
        if (s.release[i]>=0 && (s.pos[i]<0 || behind(s,i)<=s.release[i])) s.release[i]=-1;
}
void next(State& s) {
    s.movement=0;
    if (*std::max_element(s.pos.begin(),s.pos.end())<0) {s.terminal=3; return;}
    if (++s.slot==3) {s.slot=0; s.round=(s.round+1)%12;}
}
void land(State& s, int n) {
    int& p=s.pos[s.slot];
    int old=p;
    p=std::min(32,p+n);
    refresh(s);
    if (p==32) {s.terminal=s.slot; return;}
    if ((p==2 || p==6 || p==12 || p==17 || p==22 || p==27) && !(s.steady & (1<<s.slot))) {
        s.movement=p-old;
        return;
    }
    next(s);
}
void dispatch(State& s) {
    while (s.terminal<0 && s.movement==0) {
        int i=s.slot, bit=1<<i;
        if (s.pos[i]<0 || s.release[i]>=0) next(s);
        else if (s.skip & bit) {s.skip ^= bit; next(s);}
        else {
            int amount=(s.steady & bit) ? 4 : order[i][s.round];
            if (s.pos[i]+amount>=32) s.movement=-amount;
            else land(s,amount);
        }
    }
}
State resolve(State s, int card) {
    int i=s.slot, bit=1<<i, p=s.pos[i];
    bool stretch=s.movement<0;
    int leading_slot=std::max_element(s.pos.begin(),s.pos.end())-s.pos.begin();
    bool leads=i==leading_slot;
    if (card==20 || (card==18 && stretch)) {
        s.pos[i]=-1;
        s.steady &= ~bit;
        s.skip &= ~bit;
        refresh(s);
        next(s);
    } else if (card==15 || (card==19 && !stretch)) {
        int n=behind(s,i);
        if (n) {s.release[i]=card==15 ? 0 : n-1; next(s);}
        else if (stretch) land(s,-s.movement);
        else next(s);
    } else if (card==12 || (card==11 && stretch)) {
        if (!stretch) s.skip |= bit;
        next(s);
    } else if (stretch) {
        if (card==19 && leads) next(s);
        else land(s,card==8 ? std::min(2,-s.movement) : 32-p);
    } else if (card==1 || card==6 || card==7 || card==17) {
        land(s,card==1 ? 2 : card==6 ? 4 : card==7 ? 5 : 1);
    } else if (card==9) {s.steady |= bit; next(s);}
    else if (card==10 && !leads) land(s,s.movement);
    else if (card==16 && s.pos[leading_slot]-1>p) land(s,s.pos[leading_slot]-1-p);
    else next(s);
    dispatch(s);
    return s;
}

// Unique mixed-radix cards. The equivalent +2 cards have radix six and
// skips radix four, remaining cards have radix two. This differs from the Roc key.
struct Choice {unsigned kind, multiplicity, decrement;};
using Row = std::array<unsigned,14>;
std::map<State,unsigned> ids;
std::vector<State> states(4);
std::vector<Row> rows(4);
unsigned intern(State s) {
    if (s.terminal>=0) return s.terminal;
    auto [where,added]=ids.emplace(s,states.size());
    if (added) {states.push_back(s); rows.emplace_back();}
    return where->second;
}

int main(int argc,char** argv) {
    if (argc!=4) return 2;
    for (int i=0;i<3;++i) order[i]=programmes.at(argv[i+1]);
    std::array<unsigned,14> weights;
    unsigned cardinality=1;
    for (unsigned i=0;i<14;++i) {weights[i]=cardinality; cardinality*=initial_counts[i]+1;}
    std::vector<std::vector<Choice>> choices(cardinality);
    for (unsigned word=0;word<cardinality;++word) {
        for (unsigned i=0;i<14;++i) {
            unsigned n=(word/weights[i]) % (initial_counts[i]+1);
            if (n) choices[word].push_back({i,n,weights[i]});
        }
    }
    State initial;
    dispatch(initial);
    std::unordered_map<Mass,Mass> current,layer;
    current[Mass(intern(initial))*cardinality+cardinality-1]=permutations;
    std::array<Mass,4> result{};
    for (unsigned left=20;left>0 && !current.empty();--left) {
        for (auto [key,mass] : current) {
            unsigned id=key/cardinality,word=key%cardinality;
            if (rows[id][0]==0) {
                // A zero-initialized row is distinguished from a built row by
                // storing child IDs incremented by one.
                auto s=states[id];
                Row row;
                for (unsigned j=0;j<14;++j) row[j]=1+intern(resolve(s,cards[j]));
                rows[id]=row;
            }
            assert(mass%left==0);
            for (auto choice : choices[word]) {
                unsigned child=rows[id][choice.kind]-1;
                Mass contribution=(mass/left)*choice.multiplicity;
                if (child<4) result[child]+=contribution;
                else layer[Mass(child)*cardinality+word-choice.decrement]+=contribution;
            }
        }
        current.clear();
        layer.swap(current);
    }
    Mass open=0;
    for (auto [key,mass] : current) open+=mass;
    Mass total=open;
    for (Mass mass : result) {std::cout<<mass<<' '; total+=mass;}
    std::cout<<open<<'\n';
    assert(total==permutations);
}
